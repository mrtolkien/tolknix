// A local proxy for a home line that loses new IPv4 connections (NURO, MAP-E:
// the whole home shares 240 ports per destination).
//
// It connects directly. Only when nothing answers after a short wait does it
// also try through an SSH tunnel to a server with an IPv4 address of its own,
// and the first connection that opens is used. Nothing is sent before that, so
// no request goes twice.
//
// One port speaks HTTP CONNECT and SOCKS5. It also serves /proxy.pac, which
// macOS reads: when this program does not run, macOS connects directly.
// /status counts the connections of each way.
package main

import (
	"bufio"
	"context"
	"encoding/binary"
	"errors"
	"flag"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/netip"
	"strconv"
	"sync/atomic"
	"syscall"
	"time"
)

const patience = 15 * time.Second

type dialFunc func(ctx context.Context, address string) (net.Conn, error)

type proxy struct {
	listen string
	wait   time.Duration
	lookup func(ctx context.Context, host string) ([]netip.Addr, error)
	direct dialFunc
	server dialFunc

	viaDirect, viaServer, failed atomic.Int64
}

var shared = netip.MustParsePrefix("100.64.0.0/10") // Tailscale

// publicIPv4 returns the first address that the server could reach for us. A
// host with any private address belongs to this network, and never leaves it.
func publicIPv4(addrs []netip.Addr) (found netip.Addr) {
	for _, a := range addrs {
		a = a.Unmap()
		if a.IsPrivate() || !a.IsGlobalUnicast() || shared.Contains(a) {
			return netip.Addr{}
		}
		if a.Is4() && !found.IsValid() {
			found = a
		}
	}
	return found
}

func (p *proxy) dial(ctx context.Context, host, port string) (net.Conn, error) {
	ctx, cancel := context.WithTimeout(ctx, patience)
	defer cancel()

	var addrs []netip.Addr
	if a, err := netip.ParseAddr(host); err == nil {
		addrs = []netip.Addr{a}
	} else if addrs, err = p.lookup(ctx, host); err != nil {
		p.failed.Add(1)
		return nil, err
	}
	v4 := publicIPv4(addrs)

	type result struct {
		conn net.Conn
		err  error
		way  *atomic.Int64
	}
	results := make(chan result, 2)
	try := func(dial dialFunc, address string, way *atomic.Int64) {
		conn, err := dial(ctx, address)
		results <- result{conn, err, way}
	}

	go try(p.direct, net.JoinHostPort(host, port), &p.viaDirect)
	open := 1
	var late <-chan time.Time
	if v4.IsValid() {
		timer := time.NewTimer(p.wait)
		defer timer.Stop()
		late = timer.C
	}
	second := func() {
		late = nil
		open++
		go try(p.server, net.JoinHostPort(v4.String(), port), &p.viaServer)
	}

	var first error
	for open > 0 {
		select {
		case <-late:
			second()
		case r := <-results:
			open--
			if r.err == nil {
				r.way.Add(1)
				// The one that is left ends with ctx, or opened just now
				go func(left int) {
					for range left {
						if other := <-results; other.conn != nil {
							other.conn.Close()
						}
					}
				}(open)
				return r.conn, nil
			}
			if first == nil {
				first = r.err
			}
			// A refusal is an answer: the server would get the same one
			if late != nil && !errors.Is(r.err, syscall.ECONNREFUSED) {
				second()
			}
		}
	}
	p.failed.Add(1)
	return nil, first
}

// throughSocks connects through the SOCKS5 port that `ssh -D` opens.
func throughSocks(tunnel string) dialFunc {
	return func(ctx context.Context, address string) (net.Conn, error) {
		target, err := netip.ParseAddrPort(address)
		if err != nil {
			return nil, err
		}
		conn, err := (&net.Dialer{}).DialContext(ctx, "tcp", tunnel)
		if err != nil {
			return nil, err
		}
		stop := context.AfterFunc(ctx, func() { conn.Close() })
		ip := target.Addr().As4()
		ask := append([]byte{5, 1, 0, 5, 1, 0, 1}, ip[:]...)
		ask = binary.BigEndian.AppendUint16(ask, target.Port())
		answer := make([]byte, 12) // the method (2), then the reply for an IPv4 address (10)
		if _, err = conn.Write(ask); err == nil {
			_, err = io.ReadFull(conn, answer)
		}
		if err == nil && answer[3] != 0 {
			err = fmt.Errorf("the server did not connect: SOCKS code %d", answer[3])
		}
		if !stop() && err == nil {
			err = ctx.Err()
		}
		if err != nil {
			conn.Close()
			return nil, err
		}
		return conn, nil
	}
}

func (p *proxy) handle(client net.Conn) {
	defer client.Close()
	client.SetDeadline(time.Now().Add(patience))
	in := bufio.NewReader(client)
	start, err := in.Peek(1)
	if err != nil {
		return
	}
	if start[0] == 5 {
		p.handleSocks(client, in)
	} else {
		p.handleHTTP(client, in)
	}
}

func (p *proxy) handleSocks(client net.Conn, in *bufio.Reader) {
	head := make([]byte, 2)
	if _, err := io.ReadFull(in, head); err != nil {
		return
	}
	if _, err := in.Discard(int(head[1])); err != nil {
		return
	}
	client.Write([]byte{5, 0})

	reply := func(code byte) { client.Write([]byte{5, code, 0, 1, 0, 0, 0, 0, 0, 0}) }
	ask := make([]byte, 4)
	if _, err := io.ReadFull(in, ask); err != nil {
		return
	}
	if ask[1] != 1 { // CONNECT only
		reply(7)
		return
	}
	size := 0
	switch ask[3] {
	case 1:
		size = 4
	case 4:
		size = 16
	case 3:
		n, err := in.ReadByte()
		if err != nil {
			return
		}
		size = int(n)
	default:
		reply(8)
		return
	}
	rest := make([]byte, size+2)
	if _, err := io.ReadFull(in, rest); err != nil {
		return
	}
	host := string(rest[:size])
	if ask[3] != 3 {
		a, _ := netip.AddrFromSlice(rest[:size])
		host = a.Unmap().String()
	}
	port := strconv.Itoa(int(binary.BigEndian.Uint16(rest[size:])))

	remote, err := p.dial(context.Background(), host, port)
	if err != nil {
		reply(4)
		return
	}
	reply(0)
	relay(client, in, remote)
}

func (p *proxy) handleHTTP(client net.Conn, in *bufio.Reader) {
	request, err := http.ReadRequest(in)
	if err != nil {
		return
	}
	answer := func(status int, kind, body string) {
		fmt.Fprintf(client, "HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s",
			status, http.StatusText(status), kind, len(body), body)
	}
	if request.Method != http.MethodConnect {
		switch {
		case request.URL.IsAbs():
			answer(http.StatusNotImplemented, "text/plain", "Only CONNECT and SOCKS5 are supported.\n")
		case request.URL.Path == "/proxy.pac":
			answer(http.StatusOK, "application/x-ns-proxy-autoconfig", fmt.Sprintf(pac, p.listen))
		case request.URL.Path == "/status":
			answer(http.StatusOK, "application/json", fmt.Sprintf("{\"direct\":%d,\"server\":%d,\"failed\":%d}\n",
				p.viaDirect.Load(), p.viaServer.Load(), p.failed.Load()))
		default:
			answer(http.StatusNotFound, "text/plain", "Not found.\n")
		}
		return
	}
	host, port, err := net.SplitHostPort(request.Host)
	if err != nil {
		answer(http.StatusBadRequest, "text/plain", "CONNECT needs a host and a port.\n")
		return
	}
	remote, err := p.dial(context.Background(), host, port)
	if err != nil {
		answer(http.StatusBadGateway, "text/plain", err.Error()+"\n")
		return
	}
	io.WriteString(client, "HTTP/1.1 200 Connection established\r\n\r\n")
	relay(client, in, remote)
}

// relay copies both ways until each side has finished.
func relay(client net.Conn, in *bufio.Reader, remote net.Conn) {
	defer remote.Close()
	client.SetDeadline(time.Time{})
	done := make(chan struct{})
	copyTo := func(to, from net.Conn, source io.Reader) {
		_, err := io.Copy(to, source)
		if half, ok := to.(interface{ CloseWrite() error }); ok && err == nil {
			half.CloseWrite()
			return
		}
		to.Close()
		from.Close()
	}
	go func() {
		defer close(done)
		// What the client sent early sits in the buffer
		if n := in.Buffered(); n > 0 {
			early, _ := in.Peek(n)
			if _, err := remote.Write(early); err != nil {
				client.Close()
				remote.Close()
				return
			}
		}
		copyTo(remote, client, client)
	}()
	copyTo(client, remote, remote)
	<-done
}

// macOS falls back to DIRECT when this program does not answer.
const pac = `function FindProxyForURL(url, host) {
  if (url.substring(0, 6) !== "https:" && url.substring(0, 4) !== "wss:") return "DIRECT";
  if (isPlainHostName(host) || dnsDomainIs(host, ".local") || dnsDomainIs(host, ".ts.net") || host.indexOf(":") !== -1) return "DIRECT";
  if (/^(0|10|127|169\.254|192\.168|172\.(1[6-9]|2\d|3[01])|100\.(6[4-9]|[7-9]\d|1[01]\d|12[0-7]))\.[\d.]+$/.test(host)) return "DIRECT";
  return "PROXY %s; DIRECT";
}
`

func main() {
	listen := flag.String("listen", "127.0.0.1:14240", "address of the proxy")
	tunnel := flag.String("tunnel", "127.0.0.1:14241", "SOCKS5 address of the tunnel to the server")
	wait := flag.Duration("wait", 300*time.Millisecond, "time that a direct connection has before the server is tried")
	flag.Parse()

	dialer := &net.Dialer{}
	p := &proxy{
		listen: *listen,
		wait:   *wait,
		lookup: func(ctx context.Context, host string) ([]netip.Addr, error) {
			return net.DefaultResolver.LookupNetIP(ctx, "ip", host)
		},
		direct: func(ctx context.Context, address string) (net.Conn, error) {
			return dialer.DialContext(ctx, "tcp", address)
		},
		server: throughSocks(*tunnel),
	}
	listener, err := net.Listen("tcp", *listen)
	if err != nil {
		log.Fatal(err)
	}
	for {
		client, err := listener.Accept()
		if err != nil {
			log.Print(err)
			time.Sleep(100 * time.Millisecond)
			continue
		}
		go p.handle(client)
	}
}
