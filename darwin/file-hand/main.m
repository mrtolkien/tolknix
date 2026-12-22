// Hands files from a terminal to macOS applications, for Yazi.
//
//   file-hand drag <file>...            a small tile under the pointer: drag it to
//                                       any application. It closes after the drop,
//                                       on a plain click, or after 30 seconds.
//   file-hand copy <file>...            copies the files, as Command + C does in
//                                       the Finder: paste them in any application
//   file-hand render <png> <file>...    draws the tile into a file, to look at it
//
// Ghostty cannot start a drag for the programs that run in it. When it supports
// the whole drag and drop protocol of kitty, Yazi does this on its own.

#import <AppKit/AppKit.h>

static const CGFloat kHeight = 64;
static const CGFloat kIcon = 40;
static const CGFloat kPad = 12;
static const CGFloat kMaxText = 260;

@interface Tile : NSView <NSDraggingSource>
@property(copy) NSArray<NSURL *> *files;
@end

@implementation Tile {
  NSPoint _pressed;
}

- (NSString *)title {
  if (self.files.count == 1) return self.files[0].lastPathComponent;
  return [NSString stringWithFormat:@"%lu files", (unsigned long)self.files.count];
}

- (NSDictionary *)textStyle:(CGFloat)size color:(NSColor *)color {
  NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
  style.lineBreakMode = NSLineBreakByTruncatingMiddle;
  return @{
    NSFontAttributeName : [NSFont systemFontOfSize:size weight:NSFontWeightMedium],
    NSForegroundColorAttributeName : color,
    NSParagraphStyleAttributeName : style,
  };
}

- (NSSize)fittingSize {
  CGFloat title = [[self title] sizeWithAttributes:[self textStyle:13 color:NSColor.whiteColor]].width;
  return NSMakeSize(kPad * 3 + kIcon + ceil(MIN(MAX(title, 90), kMaxText)), kHeight);
}

- (void)drawRect:(NSRect)dirty {
  (void)dirty;
  NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 1, 1) xRadius:12 yRadius:12];
  [[NSColor colorWithSRGBRed:0.12 green:0.12 blue:0.14 alpha:0.97] setFill];
  [shape fill];
  [[NSColor colorWithWhite:1 alpha:0.18] setStroke];
  [shape stroke];

  NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:self.files[0].path];
  [icon drawInRect:NSMakeRect(kPad, (kHeight - kIcon) / 2, kIcon, kIcon)];

  CGFloat x = kPad * 2 + kIcon;
  CGFloat width = self.bounds.size.width - x - kPad;
  [[self title] drawInRect:NSMakeRect(x, 32, width, 18) withAttributes:[self textStyle:13 color:NSColor.whiteColor]];
  [@"Drag to an app" drawInRect:NSMakeRect(x, 14, width, 16)
                 withAttributes:[self textStyle:11 color:[NSColor colorWithWhite:1 alpha:0.6]]];
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
  (void)event;
  return YES;
}

- (void)mouseDown:(NSEvent *)event {
  _pressed = event.locationInWindow;
}

- (void)mouseUp:(NSEvent *)event {
  (void)event;
  [NSApp terminate:nil];
}

- (void)mouseDragged:(NSEvent *)event {
  NSPoint now = event.locationInWindow;
  if (hypot(now.x - _pressed.x, now.y - _pressed.y) < 3) return;
  NSMutableArray *items = [NSMutableArray array];
  for (NSURL *file in self.files) {
    NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:file];
    [item setDraggingFrame:NSMakeRect(now.x - kIcon / 2, now.y - kIcon / 2, kIcon, kIcon)
                  contents:[NSWorkspace.sharedWorkspace iconForFile:file.path]];
    [items addObject:item];
  }
  [self beginDraggingSessionWithItems:items event:event source:self];
  self.window.alphaValue = 0;
}

// Copy only: a drop on a Finder folder never moves the file away from Yazi.
- (NSDragOperation)draggingSession:(NSDraggingSession *)session
    sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
  (void)session, (void)context;
  return NSDragOperationCopy;
}

- (void)draggingSession:(NSDraggingSession *)session
           endedAtPoint:(NSPoint)point
              operation:(NSDragOperation)operation {
  (void)session, (void)point;
  if (operation == NSDragOperationNone) {
    self.window.alphaValue = 1; // dropped nowhere: try again
    return;
  }
  // Some applications read the files after the drop.
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    [NSApp terminate:nil];
  });
}
@end

static Tile *MakeTile(NSArray<NSURL *> *files) {
  Tile *tile = [Tile new];
  tile.files = files;
  tile.frame = (NSRect){NSZeroPoint, tile.fittingSize};
  return tile;
}

static void Drag(NSArray<NSURL *> *files) {
  NSApplication *app = NSApplication.sharedApplication;
  app.activationPolicy = NSApplicationActivationPolicyAccessory;
  Tile *tile = MakeTile(files);

  NSPoint mouse = NSEvent.mouseLocation;
  NSRect frame = tile.frame;
  frame.origin = NSMakePoint(mouse.x - kPad - kIcon / 2, mouse.y - kHeight / 2);
  for (NSScreen *screen in NSScreen.screens) {
    if (!NSMouseInRect(mouse, screen.frame, NO)) continue;
    NSRect area = screen.visibleFrame;
    frame.origin.x = MAX(NSMinX(area), MIN(frame.origin.x, NSMaxX(area) - frame.size.width));
    frame.origin.y = MAX(NSMinY(area), MIN(frame.origin.y, NSMaxY(area) - frame.size.height));
  }

  // The terminal keeps the keyboard: the panel never activates this program.
  NSPanel *panel =
      [[NSPanel alloc] initWithContentRect:frame
                                 styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                   backing:NSBackingStoreBuffered
                                     defer:NO];
  panel.opaque = NO;
  panel.backgroundColor = NSColor.clearColor;
  panel.hasShadow = YES;
  panel.hidesOnDeactivate = NO;
  panel.level = NSPopUpMenuWindowLevel;
  panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorIgnoresCycle;
  panel.contentView = tile;
  [panel orderFrontRegardless];

  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 30 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
    if (panel.alphaValue > 0) [NSApp terminate:nil];
  });
  [app run];
}

static BOOL Copy(NSArray<NSURL *> *files) {
  // FILE_HAND_PASTEBOARD names another pasteboard, to test without the real one.
  NSString *name = NSProcessInfo.processInfo.environment[@"FILE_HAND_PASTEBOARD"];
  NSPasteboard *board = name ? [NSPasteboard pasteboardWithName:name] : NSPasteboard.generalPasteboard;
  [board clearContents];
  return [board writeObjects:files];
}

static BOOL Render(NSArray<NSURL *> *files, NSString *path) {
  Tile *tile = MakeTile(files);
  NSBitmapImageRep *image = [tile bitmapImageRepForCachingDisplayInRect:tile.bounds];
  [tile cacheDisplayInRect:tile.bounds toBitmapImageRep:image];
  return [[image representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:path atomically:YES];
}

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    NSString *command = argc > 1 ? @(argv[1]) : @"";
    int first = [command isEqual:@"render"] ? 3 : 2;
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (int i = first; i < argc; i++) {
      NSURL *file = [NSURL fileURLWithFileSystemRepresentation:argv[i] isDirectory:NO relativeToURL:nil].absoluteURL;
      if ([file checkResourceIsReachableAndReturnError:nil]) [files addObject:[NSURL fileURLWithPath:file.path]];
    }
    if (files.count == 0) {
      fprintf(stderr, "usage: file-hand drag|copy <file>... | render <png> <file>...\n");
      return 1;
    }
    if ([command isEqual:@"drag"]) {
      Drag(files);
      return 0;
    }
    if ([command isEqual:@"copy"]) return Copy(files) ? 0 : 1;
    if ([command isEqual:@"render"]) return Render(files, @(argv[2])) ? 0 : 1;
    return 1;
  }
}
