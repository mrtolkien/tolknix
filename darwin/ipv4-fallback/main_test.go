package main

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"net/netip"
	"syscall"
	"testing"
	"time"
)

func hang(ctx context.Context, _ string) (net.Conn, error) {
	<-ctx.Done()
	return nil, ctx.Err()
}

// echo starts a host that sends back what it gets, and returns a way to dial it.
func echo(t *testing.T) dialFunc {
	t.Helper()
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go func() { io.Copy(c, c); c.Close() }()
		}
	}()
	return func(ctx context.Context, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "tcp", l.Addr().String())
	}
}

func newProxy(direct, server dialFunc, addr string) *proxy {
	return &proxy{listen: "127.0.0.1:1", wait: 20 * time.Millisecond, direct: direct, server: server,
		lookup: func(context.Context, string) ([]netip.Addr, error) {
			return []netip.Addr{netip.MustParseAddr(addr)}, nil
		}}
}

func TestDirectAnswerNeverUsesTheServer(t *testing.T) {
	p := newProxy(echo(t), func(context.Context, string) (net.Conn, error) {
		t.Error("the server was tried")
		return nil, errors.New("no")
	}, "1.1.1.1")
	c, err := p.dial(context.Background(), "example.com", "443")
	if err != nil || p.viaDirect.Load() != 1 {
		t.Fatal(err, p.viaDirect.Load())
	}
	c.Close()
}

func TestNoAnswerUsesTheServer(t *testing.T) {
	p := newProxy(hang, echo(t), "1.1.1.1")
	c, err := p.dial(context.Background(), "example.com", "443")
	if err != nil || p.viaServer.Load() != 1 {
		t.Fatal(err, p.viaServer.Load())
	}
	c.Close()
}

func TestDeadTunnelLeavesTheDirectWay(t *testing.T) {
	open := echo(t)
	slow := func(ctx context.Context, a string) (net.Conn, error) {
		time.Sleep(80 * time.Millisecond)
		return open(ctx, a)
	}
	p := newProxy(slow, func(context.Context, string) (net.Conn, error) { return nil, syscall.ECONNREFUSED }, "1.1.1.1")
	c, err := p.dial(context.Background(), "example.com", "443")
	if err != nil || p.viaDirect.Load() != 1 {
		t.Fatal(err)
	}
	c.Close()
}

func TestRefusalAndPrivateHostsStayHere(t *testing.T) {
	never := func(context.Context, string) (net.Conn, error) {
		t.Error("the server was tried")
		return nil, errors.New("no")
	}
	refuse := func(context.Context, string) (net.Conn, error) { return nil, syscall.ECONNREFUSED }
	if _, err := newProxy(refuse, never, "1.1.1.1").dial(context.Background(), "example.com", "443"); !errors.Is(err, syscall.ECONNREFUSED) {
		t.Fatal(err)
	}
	for _, addr := range []string{"192.168.1.2", "100.86.45.15", "127.0.0.1", "fd7a:115c:a1e0::53", "2606:4700::1111"} {
		ctx, cancel := context.WithTimeout(context.Background(), 60*time.Millisecond)
		if _, err := newProxy(hang, never, addr).dial(ctx, "home.example", "443"); err == nil {
			t.Fatal(addr)
		}
		cancel()
	}
}

// Both protocols, with bytes sent before the answer, and a half-closed connection.
func TestProtocols(t *testing.T) {
	for name, ask := range map[string]string{
		"connect": "CONNECT example.com:443 HTTP/1.1\r\nHost: example.com:443\r\n\r\n",
		"socks":   "\x05\x01\x00\x05\x01\x00\x03\x0bexample.com\x01\xbb",
	} {
		t.Run(name, func(t *testing.T) {
			l, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			defer l.Close()
			go func() {
				c, _ := l.Accept()
				newProxy(hang, echo(t), "1.1.1.1").handle(c)
			}()
			c, err := net.Dial("tcp", l.Addr().String())
			if err != nil {
				t.Fatal(err)
			}
			defer c.Close()
			c.SetDeadline(time.Now().Add(5 * time.Second))
			io.WriteString(c, ask+"early")
			in := bufio.NewReader(c)
			if name == "socks" {
				in.Discard(12)
			} else {
				for line := "-"; line != "\r\n"; {
					if line, err = in.ReadString('\n'); err != nil {
						t.Fatal(err)
					}
				}
			}
			io.WriteString(c, " late")
			c.(*net.TCPConn).CloseWrite()
			if got, _ := io.ReadAll(in); string(got) != "early late" {
				t.Fatalf("%q", got)
			}
		})
	}
}
