// The companion of OmniWM: what OmniWM itself cannot do on this machine.
//
//   omniwm-companion                 the agent, started by launchd:
//     - a pink edge on each side of a display where windows are hidden
//     - an orange border around the Quake terminal while it has the focus, as
//       OmniWM draws around its floating windows, but not around its terminal
//     - the pointer disappears while typing and comes back when it moves
//     - the pointer rests just below the top edge before the macOS menu bar shows
//   omniwm-companion keymap          shows or hides the keymap drawing
//   omniwm-companion quake           says that the terminal opens or closes
//   omniwm-companion quit <pid>      quits an app as Command + Q does
//   omniwm-companion render <json> <png>   draws the keymap into a file
//   omniwm-companion render-border <png>   draws a corner of the terminal border
//
// It needs no permission: it reads OmniWM's own event stream, the system's count
// of key presses (never which key), and pointer movements.

#import <AppKit/AppKit.h>
#import <IOKit/hidsystem/IOLLEvent.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>

static NSString *const kCtl = @"/opt/homebrew/bin/omniwmctl";
static NSString *const kKeymapNote = @"tolki.omniwm-companion.keymap";
static NSString *const kQuakeNote = @"tolki.omniwm-companion.quake";

static NSColor *Hex(unsigned v) {
  return [NSColor colorWithSRGBRed:((v >> 16) & 255) / 255.0
                             green:((v >> 8) & 255) / 255.0
                              blue:(v & 255) / 255.0
                             alpha:1];
}

#pragma mark - Panels

static NSPanel *MakePanel(NSRect frame, NSInteger level) {
  NSPanel *panel =
      [[NSPanel alloc] initWithContentRect:frame
                                 styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                   backing:NSBackingStoreBuffered
                                     defer:NO];
  panel.opaque = NO;
  panel.backgroundColor = NSColor.clearColor;
  panel.hasShadow = NO;
  panel.ignoresMouseEvents = YES;
  panel.hidesOnDeactivate = NO;
  panel.releasedWhenClosed = NO;
  panel.animationBehavior = NSWindowAnimationBehaviorNone;
  panel.level = level;
  panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                             NSWindowCollectionBehaviorStationary |
                             NSWindowCollectionBehaviorIgnoresCycle;
  return panel;
}

#pragma mark - Edge glow

static NSRect Frame(NSDictionary *f) {
  return NSMakeRect([f[@"x"] doubleValue], [f[@"y"] doubleValue], [f[@"width"] doubleValue],
                    [f[@"height"] doubleValue]);
}

// One fixed panel per display edge, below every window: it shows in the gap
// around the tiles and never has to follow a window.
@interface EdgeGlow : NSObject
- (void)stop;
@property(copy) void (^onFocus)(void);
@end

@implementation EdgeGlow {
  NSMutableDictionary<NSString *, NSPanel *> *_panels; // "<display>/before|after"
  NSArray *_displays, *_workspaces;
  NSTask *_stream;
  NSMutableData *_buffer;
}

- (instancetype)init {
  self = [super init];
  _panels = [NSMutableDictionary dictionary];
  [self start];
  return self;
}

- (void)stop {
  _stream.terminationHandler = nil;
  [_stream terminate];
}

// Without OmniWM there is nothing true to show, so everything hides.
- (void)retry {
  for (NSPanel *panel in _panels.allValues) [panel orderOut:nil];
  [_panels removeAllObjects];
  _displays = nil;
  _stream = nil;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    [self start];
  });
}

- (void)placeOn:(NSArray *)displays {
  const CGFloat depth = 14;
  if (![displays isKindOfClass:NSArray.class]) return;
  // The event also comes with every workspace switch.
  NSMutableArray *shape = [NSMutableArray array];
  for (NSDictionary *display in displays) {
    [shape addObject:[display dictionaryWithValuesForKeys:@[ @"id", @"frame", @"orientation", @"barFrames" ]]];
  }
  if ([shape isEqual:_displays]) return;
  _displays = shape;
  for (NSPanel *panel in _panels.allValues) [panel orderOut:nil];
  [_panels removeAllObjects];
  for (NSDictionary *display in displays) {
    NSRect area = Frame(display[@"frame"]);
    // The workspace bar covers the top edge.
    for (NSDictionary *bar in display[@"barFrames"]) {
      NSRect frame = Frame(bar);
      if (NSMaxY(frame) >= NSMaxY(area) - 1) area.size.height = NSMinY(frame) - NSMinY(area);
    }
    BOOL vertical = [display[@"orientation"] isEqual:@"vertical"];
    for (NSString *side in @[ @"before", @"after" ]) {
      BOOL after = [side isEqual:@"after"];
      // A vertical strip starts at the bottom of the display.
      NSRect frame = vertical ? NSMakeRect(area.origin.x, after ? NSMaxY(area) - depth : area.origin.y,
                                           area.size.width, depth)
                              : NSMakeRect(after ? NSMaxX(area) - depth : area.origin.x, area.origin.y, depth,
                                           area.size.height);
      NSPanel *panel = MakePanel(frame, NSNormalWindowLevel - 1);
      panel.alphaValue = 0;
      NSView *view = panel.contentView;
      view.wantsLayer = YES;
      CAGradientLayer *glow = [CAGradientLayer layer];
      glow.frame = view.bounds;
      NSColor *pink = Hex(0xFF4DA6);
      glow.colors = @[ (id)pink.CGColor, (id)pink.CGColor, (id)[pink colorWithAlphaComponent:0].CGColor ];
      glow.locations = @[ @0, @0.35, @1 ];
      CGPoint low = CGPointMake(vertical ? 0.5 : 0, vertical ? 0 : 0.5);
      CGPoint high = CGPointMake(vertical ? 0.5 : 1, vertical ? 1 : 0.5);
      glow.startPoint = after ? high : low;
      glow.endPoint = after ? low : high;
      [view.layer addSublayer:glow];
      [panel orderFrontRegardless];
      _panels[[NSString stringWithFormat:@"%@/%@", display[@"id"], side]] = panel;
    }
  }
  [self show:_workspaces];
}

- (void)start {
  _buffer = [NSMutableData data];
  NSTask *task = [NSTask new];
  task.executableURL = [NSURL fileURLWithPath:kCtl];
  task.arguments = @[ @"subscribe", @"display-changed,layout-changed,focus", @"--format", @"ndjson" ];
  NSPipe *out = [NSPipe pipe];
  task.standardOutput = out;
  task.standardError = NSFileHandle.fileHandleWithNullDevice;
  __weak EdgeGlow *weak = self;
  out.fileHandleForReading.readabilityHandler = ^(NSFileHandle *handle) {
    NSData *data = handle.availableData;
    if (!data.length) {
      handle.readabilityHandler = nil;
      return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
      [weak take:data];
    });
  };
  task.terminationHandler = ^(NSTask *ended) {
    (void)ended;
    dispatch_async(dispatch_get_main_queue(), ^{
      [weak retry];
    });
  };
  if ([task launchAndReturnError:nil]) {
    _stream = task;
  } else {
    [self retry];
  }
}

- (void)take:(NSData *)data {
  [_buffer appendData:data];
  while (YES) {
    NSRange end = [_buffer rangeOfData:[NSData dataWithBytes:"\n" length:1]
                               options:0
                                 range:NSMakeRange(0, _buffer.length)];
    if (end.location == NSNotFound) return;
    NSData *line = [_buffer subdataWithRange:NSMakeRange(0, end.location)];
    [_buffer replaceBytesInRange:NSMakeRange(0, NSMaxRange(end)) withBytes:NULL length:0];
    id event = line.length ? [NSJSONSerialization JSONObjectWithData:line options:0 error:nil] : nil;
    if (![event isKindOfClass:NSDictionary.class]) continue;
    if ([event[@"channel"] isEqual:@"display-changed"]) {
      [self placeOn:[event valueForKeyPath:@"result.payload.displays"]];
    } else if ([event[@"channel"] isEqual:@"layout-changed"]) {
      [self show:[event valueForKeyPath:@"result.payload.workspaces"]];
    } else if ([event[@"channel"] isEqual:@"focus"] && self.onFocus) {
      self.onFocus();
    }
  }
}

- (void)show:(NSArray *)workspaces {
  if (![workspaces isKindOfClass:NSArray.class]) return;
  _workspaces = workspaces;
  NSMutableSet<NSString *> *lit = [NSMutableSet set];
  for (NSDictionary *workspace in workspaces) {
    if (![workspace[@"isVisible"] boolValue]) continue;
    NSString *display = [workspace valueForKeyPath:@"display.id"];
    for (NSDictionary *column in workspace[@"columns"]) {
      [lit addObject:[NSString stringWithFormat:@"%@/%@", display, column[@"viewport"]]];
    }
  }
  [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
    context.duration = 0.12;
    [self->_panels enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSPanel *panel, BOOL *stop) {
      (void)stop;
      panel.animator.alphaValue = [lit containsObject:key] ? 1 : 0;
    }];
  }];
}

@end

#pragma mark - Quake terminal border

static const CGFloat kLine = 2, kGlow = 6, kCorner = 16;

@interface QuakeRing : NSView
@end

@implementation QuakeRing

// Everything is drawn outside the terminal, which fills the middle of the view.
- (void)drawRect:(NSRect)dirty {
  (void)dirty;
  NSRect window = NSInsetRect(self.bounds, kLine + 2 * kGlow, kLine + 2 * kGlow);
  NSBezierPath *outside = [NSBezierPath bezierPathWithRect:self.bounds];
  [outside appendBezierPathWithRoundedRect:window xRadius:kCorner yRadius:kCorner];
  outside.windingRule = NSWindingRuleEvenOdd;
  [outside addClip];
  // scratchpads get the same colour from borders.floatingColor in settings.luau
  NSColor *orange = [NSColor colorWithSRGBRed:0.98 green:0.7 blue:0.53 alpha:1];
  NSShadow *glow = [NSShadow new];
  glow.shadowBlurRadius = 2 * kGlow;
  glow.shadowColor = [orange colorWithAlphaComponent:0.8];
  [glow set];
  [orange setFill];
  [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(window, -kLine, -kLine)
                                   xRadius:kCorner + kLine
                                   yRadius:kCorner + kLine] fill];
}

@end

// OmniWM's terminal takes the keyboard without making OmniWM the active app, and
// OmniWM's own events still name the window behind it. So the border goes by what
// can be seen: init.luau announces each press of the terminal's shortcut, the
// terminal has the keyboard when it appears or is clicked, and loses it to a
// click elsewhere, to another app, or to a focus change that OmniWM reports.
// Nothing runs while the terminal is closed.
@interface QuakeBorder : NSObject
- (void)focusMoved;
@end

@implementation QuakeBorder {
  NSPanel *_panel;
  NSTimer *_timer;
  CGWindowID _window;
  NSRect _terminal;
  BOOL _focused;
  NSTimeInterval _until, _shownAt;
}

static NSTimeInterval Now(void) { return NSProcessInfo.processInfo.systemUptime; }

- (instancetype)init {
  self = [super init];
  [NSDistributedNotificationCenter.defaultCenter addObserver:self
                                                    selector:@selector(toggled)
                                                        name:kQuakeNote
                                                      object:nil
                                          suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
  [NSWorkspace.sharedWorkspace.notificationCenter
      addObserverForName:NSWorkspaceDidActivateApplicationNotification
                  object:nil
                   queue:NSOperationQueue.mainQueue
              usingBlock:^(NSNotification *note) {
                NSRunningApplication *app = note.userInfo[NSWorkspaceApplicationKey];
                if (![app.bundleIdentifier isEqual:@"com.barut.OmniWM"]) [self focusMoved];
              }];
  [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                         handler:^(NSEvent *event) {
                                           (void)event;
                                           if (!self->_window) return;
                                           self->_focused = NSPointInRect(NSEvent.mouseLocation, self->_terminal);
                                           [self follow];
                                         }];
  return self;
}

- (void)toggled {
  _until = Now() + 1; // the terminal may take a moment to appear
  if (!_timer) {
    _timer = [NSTimer scheduledTimerWithTimeInterval:1.0 / 30
                                             repeats:YES
                                               block:^(NSTimer *timer) {
                                                 (void)timer;
                                                 [self follow];
                                               }];
  }
  [self follow];
}

- (void)focusMoved {
  // Opening the terminal can cause a focus event of its own.
  if (!_window || Now() - _shownAt < 0.4) return;
  _focused = NO;
  [self follow];
}

// OmniWM's bar is lower than this and its palette narrower, and its Settings
// are an ordinary window, on another level.
- (NSDictionary *)find {
  NSRunningApplication *omniwm =
      [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.barut.OmniWM"].firstObject;
  NSArray *windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
      kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
  for (NSDictionary *window in windows) {
    if ([window[(id)kCGWindowOwnerPID] intValue] != omniwm.processIdentifier) continue;
    if ([window[(id)kCGWindowLayer] integerValue] != NSFloatingWindowLevel) continue;
    NSRect frame = [self frameOf:window];
    if (frame.size.width >= 700 && frame.size.height >= 300) return window;
  }
  return nil;
}

- (NSRect)frameOf:(NSDictionary *)window {
  CGRect bounds = CGRectZero;
  CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)window[(id)kCGWindowBounds], &bounds);
  bounds.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - CGRectGetMaxY(bounds);
  return bounds;
}

// Once found, the terminal is asked for by its number, which costs little.
- (NSDictionary *)look {
  if (!_window) return [self find];
  const void *number = (const void *)(uintptr_t)_window;
  CFArrayRef one = CFArrayCreate(NULL, &number, 1, NULL);
  NSArray *found = CFBridgingRelease(CGWindowListCreateDescriptionFromArray(one));
  CFRelease(one);
  NSDictionary *window = found.firstObject;
  return [window[(id)kCGWindowIsOnscreen] boolValue] ? window : nil;
}

- (void)follow {
  NSDictionary *window = [self look];
  if (!window) {
    _window = 0;
    [_panel orderOut:nil];
    if (Now() > _until) {
      [_timer invalidate];
      _timer = nil;
    }
    return;
  }
  if (!_window) {
    _window = [window[(id)kCGWindowNumber] unsignedIntValue];
    _shownAt = Now();
    _focused = YES;
  }
  _terminal = [self frameOf:window];
  if (!_focused) {
    [_panel orderOut:nil];
    return;
  }
  CGFloat around = kLine + 2 * kGlow;
  NSRect frame = NSInsetRect(_terminal, -around, -around);
  if (!_panel) {
    _panel = MakePanel(frame, NSFloatingWindowLevel);
    _panel.contentView = [[QuakeRing alloc] initWithFrame:_panel.contentView.bounds];
  }
  if (!NSEqualRects(_panel.frame, frame)) {
    [_panel setFrame:frame display:YES];
    _panel.contentView.needsDisplay = YES;
  }
  if (!_panel.visible) [_panel orderFrontRegardless];
}

@end

#pragma mark - Pointer

@interface Pointer : NSObject
@property(copy) void (^onKey)(void);
@end

@implementation Pointer {
  uint32_t _keys;
  BOOL _hidden;
  NSTimer *_timer;
  NSMutableArray *_monitors;
  NSTimeInterval _restingSince, _lastPush;
  BOOL _menuBarFree;
}

- (instancetype)init {
  self = [super init];
  // macOS lets only the app in front hide the pointer, unless its connection
  // to the window server has this property.
  int (*connection)(void) = dlsym(RTLD_DEFAULT, "_CGSDefaultConnection");
  int (*setProperty)(int, int, CFStringRef, CFTypeRef) = dlsym(RTLD_DEFAULT, "CGSSetConnectionProperty");
  if (connection && setProperty) {
    setProperty(connection(), connection(), CFSTR("SetsCursorInBackground"), kCFBooleanTrue);
  }
  _keys = [self keyCount];
  _timer = [NSTimer scheduledTimerWithTimeInterval:0.1
                                           repeats:YES
                                             block:^(NSTimer *timer) {
                                               (void)timer;
                                               [self checkKeys];
                                             }];
  _timer.tolerance = 0.05;
  NSEventMask moves = NSEventMaskMouseMoved | NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDragged |
                      NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown;
  _monitors = [NSMutableArray array];
  [_monitors addObject:[NSEvent addGlobalMonitorForEventsMatchingMask:moves
                                                              handler:^(NSEvent *event) {
                                                                [self moved:event];
                                                              }]];
  return self;
}

- (uint32_t)keyCount {
  return CGEventSourceCounterForEventType(kCGEventSourceStateHIDSystemState, kCGEventKeyDown);
}

- (void)checkKeys {
  uint32_t keys = [self keyCount];
  if (keys == _keys) return;
  _keys = keys;
  if (self.onKey) self.onKey();
  // A chord is not typing. The right Option key is: it types the accents.
  CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
  BOOL chord = (flags & (kCGEventFlagMaskCommand | kCGEventFlagMaskControl)) ||
               ((flags & kCGEventFlagMaskAlternate) && (flags & NX_DEVICELALTKEYMASK));
  if (!chord && !_hidden && CGDisplayHideCursor(CGMainDisplayID()) == kCGErrorSuccess) _hidden = YES;
}

- (void)moved:(NSEvent *)event {
  if (_hidden) {
    CGDisplayShowCursor(CGMainDisplayID());
    _hidden = NO;
  }
  if (event.type == NSEventTypeMouseMoved) [self holdBelowMenuBar];
}

- (void)holdBelowMenuBar {
  NSPoint at = NSEvent.mouseLocation;
  NSScreen *screen = nil;
  for (NSScreen *candidate in NSScreen.screens) {
    NSRect frame = NSInsetRect(candidate.frame, 0, -1);
    if (NSPointInRect(at, frame)) screen = candidate;
  }
  if (!screen) return;
  CGFloat depth = NSMaxY(screen.frame) - at.y;
  if (depth > 60) _menuBarFree = NO;
  if (depth > 1.5 || _menuBarFree) return;
  NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
  if (now - _lastPush > 0.25) _restingSince = now;
  _lastPush = now;
  if (now - _restingSince >= 0.3) {
    _menuBarFree = YES;
    return;
  }
  CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame) - NSMaxY(screen.frame);
  CGWarpMouseCursorPosition(CGPointMake(at.x, top + 3));
  // Without this, macOS ignores the mouse for a quarter of a second.
  CGAssociateMouseAndMouseCursorPosition(true);
}

@end

#pragma mark - Keymap drawing

@interface KeymapView : NSView
@property(copy) NSDictionary *map;
@end

@implementation KeymapView

static const CGFloat kKey = 124, kGap = 6, kHands = 70, kMargin = 40;
static const CGFloat kStagger[5] = {30, 12, 0, 10, 18};

- (BOOL)isFlipped {
  return YES;
}

+ (NSSize)size {
  return NSMakeSize(2 * kMargin + 10 * kKey + 8 * kGap + kHands, 700);
}

static NSColor *Tint(NSString *name) {
  static NSDictionary *tints;
  if (!tints)
    tints = @{
      @"focus" : Hex(0x6AA8FF),
      @"size" : Hex(0xFFC130),
      @"window" : Hex(0x6FD3A0),
      @"pad" : Hex(0xFF6FA3),
      @"help" : Hex(0xC08BFF)
    };
  return tints[name ?: @""] ?: Hex(0xDDE1EE);
}

static CGFloat Text(NSString *text, NSRect box, CGFloat size, NSFontWeight weight, NSColor *color,
                    NSTextAlignment align, BOOL atBottom) {
  if (!text.length) return 0;
  NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
  style.alignment = align;
  style.lineBreakMode = NSLineBreakByWordWrapping;
  NSAttributedString *string =
      [[NSAttributedString alloc] initWithString:text
                                      attributes:@{
                                        NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
                                        NSForegroundColorAttributeName : color,
                                        NSParagraphStyleAttributeName : style
                                      }];
  NSRect used = [string boundingRectWithSize:NSMakeSize(box.size.width, 1000)
                                     options:NSStringDrawingUsesLineFragmentOrigin];
  if (atBottom) box.origin.y = NSMaxY(box) - ceil(used.size.height);
  box.size.height = ceil(used.size.height);
  [string drawWithRect:box options:NSStringDrawingUsesLineFragmentOrigin];
  return ceil(used.size.height);
}

// "app:<bundle ID>" is the icon of an app, anything else an SF Symbol.
static void Icon(NSString *name, NSRect box, NSColor *tint) {
  NSImage *image = nil;
  if ([name hasPrefix:@"app:"]) {
    NSURL *url =
        [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:[name substringFromIndex:4]];
    if (url) image = [NSWorkspace.sharedWorkspace iconForFile:url.path];
  } else if (name.length) {
    NSImageSymbolConfiguration *look = [[NSImageSymbolConfiguration
        configurationWithPointSize:box.size.height * 0.74
                            weight:NSFontWeightMedium]
        configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:tint]];
    image = [[NSImage imageWithSystemSymbolName:name
                       accessibilityDescription:nil] imageWithSymbolConfiguration:look];
  }
  if (!image) return;
  NSSize size = image.size;
  CGFloat scale = MIN(box.size.width / size.width, box.size.height / size.height);
  if (![name hasPrefix:@"app:"]) scale = MIN(scale, 1);
  NSRect fit = NSMakeRect(NSMidX(box) - size.width * scale / 2, NSMidY(box) - size.height * scale / 2,
                          size.width * scale, size.height * scale);
  [image drawInRect:fit
            fromRect:NSZeroRect
           operation:NSCompositingOperationSourceOver
            fraction:1
      respectFlipped:YES
               hints:nil];
}

static void Pill(NSString *text, NSPoint right, NSColor *color) {
  NSRect box = NSMakeRect(right.x - 30, right.y, 30, 20);
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:box xRadius:10 yRadius:10];
  [Hex(0x0E1424) setFill];
  [path fill];
  [color setStroke];
  path.lineWidth = 1.5;
  [path stroke];
  Text(text, NSOffsetRect(box, 0, 2), 12, NSFontWeightBold, color, NSTextAlignmentCenter, NO);
}

- (void)drawKey:(NSDictionary *)key at:(NSPoint)origin {
  NSRect cap = NSMakeRect(origin.x, origin.y, kKey, kKey);
  NSString *action = key[@"a"], *second = key[@"b"];
  BOOL used = action.length || second.length;
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(cap, 1, 1) xRadius:14 yRadius:14];
  [(used ? Hex(0x262A3B) : Hex(0x1B1F2C)) setFill];
  [path fill];
  [(used ? Hex(0x505872) : Hex(0x2C3244)) setStroke];
  path.lineWidth = 1.5;
  [path stroke];

  NSRect inner = NSInsetRect(cap, 10, 8);
  NSColor *tint = Tint(key[@"group"]);
  Text(key[@"k"], NSMakeRect(inner.origin.x, inner.origin.y, 40, 30), 22, NSFontWeightBold,
       used ? NSColor.whiteColor : Hex(0x5B637B), NSTextAlignmentLeft, NO);
  if (key[@"hold"]) Pill(key[@"hold"], NSMakePoint(NSMaxX(inner), inner.origin.y + 3), Hex(0xAAB3CC));
  if (!used) return;

  CGFloat low = 0;
  if (second.length) {
    low = Text([@"⌃ " stringByAppendingString:second], inner, 12, NSFontWeightMedium, Hex(0x8FB8FF),
               NSTextAlignmentCenter, YES);
  }
  NSRect upper = inner;
  upper.size.height -= low ? low + 3 : 0;
  CGFloat label = Text(action, upper, 13.5, NSFontWeightSemibold, Hex(0xF3F5FB), NSTextAlignmentCenter, YES);
  CGFloat top = inner.origin.y + 22, bottom = NSMaxY(upper) - label - 3;
  CGFloat side = MIN(38, bottom - top);
  // The icon sits between the letter and the pill when the labels are tall.
  if (side < 28) {
    side = 28;
    top = bottom - side;
  }
  Icon(key[@"icon"], NSMakeRect(cap.origin.x + 34, top + (bottom - top - side) / 2, kKey - 68, side), tint);
}

- (void)drawRect:(NSRect)dirty {
  (void)dirty;
  NSRect all = self.bounds;
  NSBezierPath *board = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(all, 1, 1) xRadius:26 yRadius:26];
  [[Hex(0x161A26) colorWithAlphaComponent:0.98] setFill];
  [board fill];
  [Hex(0x3A4158) setStroke];
  board.lineWidth = 1.5;
  [board stroke];

  NSArray *hands = self.map[@"hands"];
  CGFloat hand = 5 * kKey + 4 * kGap;
  for (NSUInteger h = 0; h < hands.count; h++) {
    CGFloat left = kMargin + h * (hand + kHands);
    NSRect head = NSMakeRect(left, 26, hand, 60);
    CGFloat used = Text(hands[h][@"name"], head, 20, NSFontWeightBold, NSColor.whiteColor, NSTextAlignmentLeft, NO);
    head.origin.y += used + 1;
    Text(hands[h][@"hold"], head, 14, NSFontWeightRegular, Hex(0xAAB3CC), NSTextAlignmentLeft, NO);
    NSArray *rows = hands[h][@"rows"];
    for (NSUInteger r = 0; r < rows.count; r++) {
      NSArray *keys = rows[r];
      for (NSUInteger c = 0; c < keys.count && c < 5; c++) {
        CGFloat drop = kStagger[h == 0 ? c : 4 - c];
        [self drawKey:keys[c] at:NSMakePoint(left + c * (kKey + kGap), 82 + drop + r * (kKey + kGap))];
      }
    }
  }

  // The rows below: a title, then icon, key and name for each entry.
  CGFloat y = 528;
  for (NSDictionary *line in self.map[@"lines"]) {
    Text(line[@"name"], NSMakeRect(kMargin, y + 9, 150, 40), 15, NSFontWeightBold, NSColor.whiteColor,
         NSTextAlignmentLeft, NO);
    NSArray *items = line[@"items"];
    CGFloat x = kMargin + 160, step = (NSMaxX(all) - kMargin - x) / MAX(items.count, 1u);
    for (NSDictionary *item in items) {
      Icon(item[@"icon"], NSMakeRect(x, y + 4, 28, 28), Tint(item[@"group"]));
      NSRect box = NSMakeRect(x + 35, y + 1, step - 41, 40);
      CGFloat used = Text(item[@"k"], box, 14, NSFontWeightBold, NSColor.whiteColor, NSTextAlignmentLeft, NO);
      box.origin.y += used;
      Text(item[@"a"], box, 12.5, NSFontWeightRegular, Hex(0xAAB3CC), NSTextAlignmentLeft, NO);
      x += step;
    }
    y += 52;
  }
}

@end

static NSDictionary *LoadKeymap(NSString *path) {
  NSData *data = [NSData dataWithContentsOfFile:path];
  id map = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
  return [map isKindOfClass:NSDictionary.class] ? map : nil;
}

// The drawing takes no focus. The chord that opened it closes it, and so does
// the next key press or click, which still reaches its app.
@interface Keymap : NSObject
- (void)keyPressed;
@end

@implementation Keymap {
  NSPanel *_panel;
  NSTimeInterval _shownAt, _closedAt;
}

- (instancetype)init {
  self = [super init];
  [NSDistributedNotificationCenter.defaultCenter addObserver:self
                                                    selector:@selector(toggle)
                                                        name:kKeymapNote
                                                      object:nil
                                          suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
  [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                         handler:^(NSEvent *event) {
                                           (void)event;
                                           [self close];
                                         }];
  return self;
}

- (void)toggle {
  NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
  if (_panel) {
    [self close];
    return;
  }
  // The key press of the chord has just closed it.
  if (now - _closedAt < 0.6) return;
  NSDictionary *map =
      LoadKeymap([NSHomeDirectory() stringByAppendingPathComponent:@".config/omniwm/keymap.json"]);
  if (!map) return;
  NSScreen *screen = NSScreen.mainScreen;
  for (NSScreen *candidate in NSScreen.screens) {
    if (NSMouseInRect(NSEvent.mouseLocation, candidate.frame, NO)) screen = candidate;
  }
  NSSize size = KeymapView.size;
  CGFloat scale = MIN(1.35, (screen.frame.size.width - 48) / size.width);
  NSRect frame = NSMakeRect(NSMidX(screen.frame) - size.width * scale / 2,
                            NSMidY(screen.frame) - size.height * scale / 2, size.width * scale, size.height * scale);
  _panel = MakePanel(NSIntegralRect(frame), NSStatusWindowLevel);
  _panel.hasShadow = YES;
  KeymapView *view = [[KeymapView alloc] initWithFrame:_panel.contentView.bounds];
  view.map = map;
  [view setBoundsSize:size];
  _panel.contentView = view;
  [_panel orderFrontRegardless];
  _shownAt = now;
}

- (void)keyPressed {
  if (_panel && NSProcessInfo.processInfo.systemUptime - _shownAt > 0.35) [self close];
}

- (void)close {
  if (!_panel) return;
  [_panel orderOut:nil];
  _panel = nil;
  _closedAt = NSProcessInfo.processInfo.systemUptime;
}

@end

#pragma mark - Commands

static int Render(NSString *json, NSString *png) {
  NSDictionary *map = LoadKeymap(json);
  if (!map) {
    fprintf(stderr, "cannot read %s\n", json.UTF8String);
    return 1;
  }
  NSSize size = KeymapView.size;
  KeymapView *view = [[KeymapView alloc] initWithFrame:NSMakeRect(0, 0, size.width, size.height)];
  view.map = map;
  NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                    pixelsWide:size.width * 2
                                                                    pixelsHigh:size.height * 2
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
  image.size = size;
  [view cacheDisplayInRect:view.bounds toBitmapImageRep:image];
  return [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:png atomically:YES]
             ? 0
             : 1;
}

int main(int argc, char **argv) {
  @autoreleasepool {
    NSString *command = argc > 1 ? @(argv[1]) : @"";
    if ([command isEqual:@"keymap"] || [command isEqual:@"quake"]) {
      NSString *note = [command isEqual:@"quake"] ? kQuakeNote : kKeymapNote;
      [NSDistributedNotificationCenter.defaultCenter postNotificationName:note
                                                                   object:nil
                                                                 userInfo:nil
                                                       deliverImmediately:YES];
      return 0;
    }
    if ([command isEqual:@"quit"] && argc == 3) {
      NSRunningApplication *target = [NSRunningApplication runningApplicationWithProcessIdentifier:atoi(argv[2])];
      return [target terminate] ? 0 : 1;
    }
    NSApplication *app = NSApplication.sharedApplication;
    // An agent that may become active would take the focus from the app in use.
    app.activationPolicy = NSApplicationActivationPolicyProhibited;
    if ([command isEqual:@"render"] && argc == 4) return Render(@(argv[2]), @(argv[3]));
    if ([command isEqual:@"render-border"] && argc == 3) {
      QuakeRing *ring = [[QuakeRing alloc] initWithFrame:NSMakeRect(0, 0, 240, 160)];
      NSBitmapImageRep *image = [ring bitmapImageRepForCachingDisplayInRect:ring.bounds];
      [ring cacheDisplayInRect:ring.bounds toBitmapImageRep:image];
      return [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:@(argv[2])
                                                                                        atomically:YES]
                 ? 0
                 : 1;
    }
    if (command.length) {
      fprintf(stderr, "usage: omniwm-companion [keymap | quake | quit <pid> | render <json> <png> | render-border <png>]\n");
      return 64;
    }
    EdgeGlow *glow = [EdgeGlow new];
    QuakeBorder *border = [QuakeBorder new];
    glow.onFocus = ^{
      [border focusMoved];
    };
    Keymap *keymap = [Keymap new];
    Pointer *pointer = [Pointer new];
    pointer.onKey = ^{
      [keymap keyPressed];
    };
    // launchd stops the agent with SIGTERM: the event stream ends with it.
    signal(SIGTERM, SIG_IGN);
    dispatch_source_t term =
        dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(term, ^{
      [glow stop];
      exit(0);
    });
    dispatch_resume(term);
    [app run];
    (void)border;
  }
  return 0;
}
