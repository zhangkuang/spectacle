#import <Carbon/Carbon.h>
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

#import "SpectacleShortcutRecorder.h"
#import "SpectacleShortcutTranslations.h"
#import "SpectacleShortcutUserDefaultsStorage.h"
#import "SpectacleWindowPositionCalculationResult.h"
#import "SpectacleWindowPositionCalculator.h"

#if !defined(__arm64__)
#error Compile the regression suite for native arm64.
#endif

static NSUInteger failures, assertions, examples, rectangles;
static NSString *suiteName, *caseName;

static void Check(BOOL condition, NSString *detail)
{
  assertions++;
  if (!condition) {
    failures++;
    fprintf(stderr, "FAIL %s / %s: %s\n", suiteName.UTF8String, caseName.UTF8String, detail.UTF8String);
  }
}

static void describe(NSString *name, void (^suite)(void))
{
  suiteName = name;
  caseName = @"setup";
  suite();
}

static void it(NSString *name, void (^test)(void))
{
  caseName = name;
  examples++;
  NSUInteger before = assertions;
  @try {
    test();
  } @catch (NSException *exception) {
    Check(NO, [NSString stringWithFormat:@"%@: %@", exception.name, exception.reason]);
  }
  if (assertions == before) {
    Check(NO, @"No assertion executed");
  }
}

static void CheckRect(CGRect actual, CGRect expected)
{
  rectangles++;
  Check(CGRectEqualToRect(actual, expected), [NSString stringWithFormat:@"expected %@, got %@",
        NSStringFromRect(expected), NSStringFromRect(actual)]);
}

static void EXP_failure(NSString *message)
{
  Check(NO, message);
}

static void TestLayouts(void)
{
#include "UpstreamLayouts.inc"
  printf("Upstream layouts: %lu cases, %lu exact CGRect comparisons\n", examples, rectangles);
  describe(@"Cross-display geometry", ^{
    SpectacleWindowPositionCalculator *calculator =
        [[SpectacleWindowPositionCalculator alloc] initWithErrorHandler:^(NSString *message) { EXP_failure(message); }];
    CGRect source = CGRectMake(81, 28, 1620, 1050);
    CGRect destination = CGRectMake(-1301.5, -211.25, 1001, 799);
    it(@"preserves fractional size on a display left and below the source", ^{
      SpectacleWindowPositionCalculationResult *result =
          [calculator calculateWindowRect:CGRectMake(233.25, 155, 317.5, 181.5)
               visibleFrameOfSourceScreen:source visibleFrameOfDestinationScreen:destination
                                   action:kSpectacleWindowActionPreviousDisplay];
      CheckRect(result.windowRect, CGRectMake(-959.5, 97.75, 317.5, 181.5));
    });
    it(@"uses the destination frame when a window is too wide", ^{
      SpectacleWindowPositionCalculationResult *result =
          [calculator calculateWindowRect:CGRectMake(105, 56, 1200, 600)
               visibleFrameOfSourceScreen:source visibleFrameOfDestinationScreen:destination
                                   action:kSpectacleWindowActionNextDisplay];
      CheckRect(result.windowRect, destination);
    });
  });
}

@interface SmokeFocus : NSObject
@property (nonatomic, weak) NSResponder *firstResponder;
@end
@implementation SmokeFocus
@end

@interface SmokeRecorder : SpectacleShortcutRecorder
@property (nonatomic, strong) SmokeFocus *focus;
@end
@implementation SmokeRecorder
- (NSWindow *)window { return (NSWindow *)(id)self.focus; }
@end

static BOOL RecorderHandlesEscape(SpectacleShortcutRecorder *recorder, NSEventModifierFlags flags)
{
  NSEvent *escape = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:flags
                                    timestamp:0 windowNumber:0 context:nil characters:@"\033"
                  charactersIgnoringModifiers:@"\033" isARepeat:NO keyCode:kVK_Escape];
  return [recorder performKeyEquivalent:escape];
}

enum {
  RecorderWidth = 140, RecorderHeight = 21, CanvasPadding = 24, CanvasScale = 2,
  CanvasWidth = (RecorderWidth + 2 * CanvasPadding) * CanvasScale,
  CanvasHeight = (RecorderHeight + 2 * CanvasPadding) * CanvasScale
};

static NSData *PaintRecorderCanvas(void (^paint)(void))
{
  NSMutableData *pixels = [NSMutableData dataWithLength:CanvasWidth * CanvasHeight * sizeof(uint64_t)];
  CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
  CGContextRef bitmap = CGBitmapContextCreate(pixels.mutableBytes, CanvasWidth, CanvasHeight, 16,
      CanvasWidth * sizeof(uint64_t), colorSpace, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder16Host);
  CGColorSpaceRelease(colorSpace);
  if (!bitmap) {
    [NSException raise:NSInternalInconsistencyException format:@"Could not allocate the recorder bitmap"];
  }
  [NSGraphicsContext saveGraphicsState];
  @try {
    CGContextScaleCTM(bitmap, CanvasScale, CanvasScale);
    CGContextTranslateCTM(bitmap, CanvasPadding, CanvasPadding);
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:bitmap flipped:NO];
    paint();
    CGContextFlush(bitmap);
  } @finally {
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(bitmap);
  }
  return pixels;
}

static NSData *RenderRecorder(SpectacleShortcutRecorder *recorder, NSRect dirtyRect)
{
  return PaintRecorderCanvas(^{ [recorder drawRect:dirtyRect]; });
}

static NSUInteger ChangedRecorderPixels(NSData *image, NSData *reference, NSRect region, BOOL inside)
{
  const uint64_t *actual = image.bytes;
  const uint64_t *expected = reference.bytes;
  NSUInteger changed = 0;
  for (NSInteger row = 0; row < CanvasHeight; row++) {
    CGFloat localY = (CanvasHeight - row - 0.5) / CanvasScale - CanvasPadding;
    for (NSInteger column = 0; column < CanvasWidth; column++) {
      NSPoint center = NSMakePoint((column + 0.5) / CanvasScale - CanvasPadding, localY);
      NSUInteger index = row * CanvasWidth + column;
      if (NSPointInRect(center, region) == inside && actual[index] != (expected ? expected[index] : 0)) {
        changed++;
      }
    }
  }
  return changed;
}

static void TestRecorderDrawing(void)
{
  describe(@"Shortcut recorder pixels", ^{
    SpectacleShortcutRecorder *recorder = [[SpectacleShortcutRecorder alloc]
        initWithFrame:NSMakeRect(0, 0, RecorderWidth, RecorderHeight)];
    NSRect bounds = recorder.bounds;
    recorder.shortcut = [[SpectacleShortcut alloc] initWithShortcutName:@"MoveToLeftHalf" shortcutKeyBinding:@"alt+cmd+left"];
    NSData *full = RenderRecorder(recorder, bounds);

    it(@"paints the straight edges in AppKit light gray", ^{
      NSData *swatch = PaintRecorderCanvas(^{
        [NSColor.lightGrayColor setFill];
        NSRectFill(bounds);
      });
      Check(ChangedRecorderPixels(full, swatch, NSMakeRect(20, 0, 100, 1), YES) == 0, @"bottom border changed color");
      Check(ChangedRecorderPixels(full, swatch, NSMakeRect(20, RecorderHeight - 1, 100, 1), YES) == 0, @"top border changed color");
    });
    it(@"draws the background and a centered, binding-specific label", ^{
      Check([recorder.shortcut.displayString isEqual:@"⌥⌘←"], @"unexpected shortcut label");
      NSRect background = NSMakeRect(20, 4, 10, 12);
      Check(ChangedRecorderPixels(full, nil, background, YES) == 10 * 12 * CanvasScale * CanvasScale,
            @"reference is missing the control background");
      SpectacleShortcut *original = recorder.shortcut;
      recorder.shortcut = [[SpectacleShortcut alloc] initWithShortcutName:@"MoveToCenter" shortcutKeyBinding:@"shift+f12"];
      NSData *other = RenderRecorder(recorder, bounds);
      recorder.shortcut = original;
      NSRect label = NSMakeRect(40, 0, 60, RecorderHeight);
      Check(ChangedRecorderPixels(full, other, label, YES) > 0, @"changing the binding left the label pixels identical");
      Check(ChangedRecorderPixels(full, other, label, NO) == 0, @"changing the binding moved pixels outside the label");
    });

    it(@"contains an oversized repaint and preserves the entire control", ^{
      NSData *image = RenderRecorder(recorder, NSMakeRect(-20, -12, 181, 51));
      NSUInteger overflow = ChangedRecorderPixels(image, nil, bounds, NO);
      NSUInteger changed = ChangedRecorderPixels(image, full, bounds, YES);
      Check(overflow == 0, [NSString stringWithFormat:@"%lu pixels painted outside bounds", overflow]);
      Check(changed == 0, [NSString stringWithFormat:@"%lu control pixels differ from a full repaint", changed]);
    });

    for (NSValue *rect in @[[NSValue valueWithRect:NSMakeRect(61, 4, 31, 12)],
                            [NSValue valueWithRect:NSMakeRect(117, 2, 18, 16)]]) {
      NSRect damage = rect.rectValue;
      it([@"partial repaint of " stringByAppendingString:NSStringFromRect(damage)], ^{
        NSData *image = RenderRecorder(recorder, damage);
        NSUInteger changed = ChangedRecorderPixels(image, full, damage, YES);
        NSUInteger outside = ChangedRecorderPixels(image, nil, damage, NO);
        Check(changed == 0, [NSString stringWithFormat:@"%lu damaged pixels differ from a full repaint", changed]);
        Check(outside == 0, [NSString stringWithFormat:@"%lu pixels changed outside the damage", outside]);
      });
    }
  });
}

static void TestModifiers(void)
{
  describe(@"Shortcut modifiers", ^{
    NSEventModifierFlags cocoaBits[] = {NSEventModifierFlagControl, NSEventModifierFlagOption,
                                        NSEventModifierFlagShift, NSEventModifierFlagCommand};
    NSUInteger carbonBits[] = {controlKey, optionKey, shiftKey, cmdKey};
    NSArray<NSString *> *symbols = @[@"⌃", @"⌥", @"⇧", @"⌘"];
    for (NSUInteger mask = 0; mask < 16; mask++) {
      NSEventModifierFlags cocoa = 0;
      NSUInteger carbon = 0;
      NSMutableString *glyphs = [NSMutableString string];
      for (NSUInteger bit = 0; bit < symbols.count; bit++) {
        if (mask & (1UL << bit)) {
          cocoa |= cocoaBits[bit];
          carbon |= carbonBits[bit];
          [glyphs appendString:symbols[bit]];
        }
      }
      it([NSString stringWithFormat:@"mask %lu (%@)", mask, glyphs], ^{
        Check([SpectacleShortcut validCocoaModifiers:cocoa] == (mask != 0), @"Cocoa validity");
        Check(![SpectacleShortcut validCocoaModifiers:carbon], @"Carbon flags mistaken for Cocoa");
        Check(SpectacleConvertCocoaModifiersToCarbon(cocoa) == carbon, @"Cocoa to Carbon");
        Check(SpectacleConvertCarbonModifiersToCocoa(carbon) == cocoa, @"Carbon to Cocoa");
        Check(SpectacleConvertModifiersToCarbonIfNecessary(carbon) == carbon, @"Carbon passthrough");
        Check(SpectacleConvertModifiersToCocoaIfNecessary(cocoa) == cocoa, @"Cocoa passthrough");
        Check([SpectacleTranslateModifiers(carbon) isEqual:glyphs], @"Carbon glyph order");
        Check([SpectacleTranslateModifiers(cocoa) isEqual:glyphs], @"Cocoa glyph order");
        SpectacleShortcut *shortcut = [[SpectacleShortcut alloc] initWithShortcutName:@"MoveToLeftHalf"
                                    shortcutKeyCode:kVK_LeftArrow shortcutModifiers:cocoa];
        Check(shortcut.shortcutModifiers == carbon, @"stored Carbon representation");
        Check([shortcut.displayString isEqual:[glyphs stringByAppendingString:@"←"]], @"display string");
      });
    }
    it(@"ignores unrelated flags", ^{
      NSUInteger noise = NSEventModifierFlagCapsLock | NSEventModifierFlagFunction | NSEventModifierFlagNumericPad;
      Check(![SpectacleShortcut validCocoaModifiers:noise], @"unrelated flags accepted");
      Check(SpectacleConvertCocoaModifiersToCarbon(noise | NSEventModifierFlagShift) == shiftKey, @"noise retained");
      Check(SpectacleConvertCarbonModifiersToCocoa(42) == 0, @"invalid Carbon bits");
    });
    it(@"applies the recorder's modifier mask before handling Escape", ^{
      SmokeRecorder *recorder = [[SmokeRecorder alloc] initWithFrame:NSZeroRect];
      recorder.focus = [SmokeFocus new];
      Check(!RecorderHandlesEscape(recorder, 0), @"unfocused recorder consumed Escape");
      recorder.focus.firstResponder = recorder;
      Check(RecorderHandlesEscape(recorder, 0), @"focused recorder ignored Escape");
      Check(RecorderHandlesEscape(recorder, NSEventModifierFlagCapsLock | NSEventModifierFlagFunction),
            @"irrelevant modifiers prevented cancellation");
      for (NSNumber *flag in @[@(NSEventModifierFlagCommand), @(NSEventModifierFlagOption),
                               @(NSEventModifierFlagControl), @(NSEventModifierFlagShift)]) {
        Check(!RecorderHandlesEscape(recorder, flag.unsignedIntegerValue),
              [NSString stringWithFormat:@"recorder discarded flag %@", flag]);
      }
      recorder.focus = nil;
    });
  });
}

@interface SmokeDefaults : NSUserDefaults
@property (nonatomic, strong) NSMutableDictionary *values;
@end

@implementation SmokeDefaults
- (NSData *)dataForKey:(NSString *)key { return self.values[key]; }
- (void)setObject:(id)value forKey:(NSString *)key { self.values[key] = value; }
@end

static NSDictionary<NSString *, NSString *> *HistoricalArchives(void)
{
  return @{
    @"MoveToLeftHalf":
        @"YnBsaXN0MDDUAQIDBAUGGRpYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0"
         "b3ASAAGGoKQHCBESVSRudWxs1AkKCwwNDg8QViRjbGFzc1ltb2RpZmllcnNXa2V5"
         "Q29kZVRuYW1lgAMRCQAQe4ACXk1vdmVUb0xlZnRIYWxm0hMUFRZaJGNsYXNzbmFt"
         "ZVgkY2xhc3Nlc18QD1NwZWN0YWNsZUhvdEtleaIXGF8QD1NwZWN0YWNsZUhvdEtl"
         "eVhOU09iamVjdF8QD05TS2V5ZWRBcmNoaXZlctEbHFRyb290gAEIERojLTI3PEJL"
         "UlxkaWtucHKBhpGarK/Bytzf5AAAAAAA"
         "AAEBAAAAAAAAAB0AAAAAAAAAAAAAAAAA"
         "AADm",
    @"MoveToRightHalf":
        @"YnBsaXN0MDDUAQIDBAUGGRpYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0"
         "b3ASAAGGoKQHCBESVSRudWxs1AkKCwwNDg8QViRjbGFzc1ltb2RpZmllcnNXa2V5"
         "Q29kZVRuYW1lgAMRCQAQfIACXxAPTW92ZVRvUmlnaHRIYWxm0hMUFRZaJGNsYXNz"
         "bmFtZVgkY2xhc3Nlc11aZXJvS2l0SG90S2V5ohcYXVplcm9LaXRIb3RLZXlYTlNP"
         "YmplY3RfEA9OU0tleWVkQXJjaGl2ZXLRGxxUcm9vdIABCBEaIy0yNzxCS1JcZGlr"
         "bnByhImUnauuvMXX2t8AAAAAAAABAQAAAAAAAAAdAAAAAAAAAAAAAAAAAAAA4Q==",
    @"MakeLarger":
        @"YnBsaXN0MDDUAQIDBAUGGRpYJHZlcnNpb25YJG9iamVjdHNZJGFyY2hpdmVyVCR0"
         "b3ASAAGGoKQHCBESVSRudWxs1AkKCwwNDg8QViRjbGFzc1ltb2RpZmllcnNXa2V5"
         "Q29kZVRuYW1lgAMRGgAQfIACWk1ha2VMYXJnZXLSExQVFlokY2xhc3NuYW1lWCRj"
         "bGFzc2VzWFpLSG90S2V5ohcYWFpLSG90S2V5WE5TT2JqZWN0XxAPTlNLZXllZEFy"
         "Y2hpdmVy0RscVHJvb3SAAQgRGiMtMjc8QktSXGRpa25wcn2CjZafoqu0xsnOAAAA"
         "AAAAAQEAAAAAAAAAHQAAAAAAAAAAAAAAAAAAANA="
  };
}

static NSData *LegacyLeftHalfVariant(NSData *original, void (^edit)(NSMutableDictionary *, NSMutableArray *))
{
  NSDictionary *archive = [NSPropertyListSerialization propertyListWithData:original
      options:NSPropertyListMutableContainers format:NULL error:NULL];
  NSMutableArray *objects = archive[@"$objects"];
  edit(objects[1], objects);
  NSData *variant = [NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListBinaryFormat_v1_0
                                                              options:0 error:NULL];
  Check(variant.length > 0 && ![variant isEqualToData:original], @"could not build the historical archive variant");
  return variant;
}

static void TestArchives(void)
{
  SmokeDefaults *defaults = [SmokeDefaults new];
  defaults.values = [NSMutableDictionary dictionary];
  Method getter = class_getClassMethod(NSUserDefaults.class, @selector(standardUserDefaults));
  IMP inMemory = imp_implementationWithBlock(^NSUserDefaults *(id receiver) { return defaults; });
  IMP original = method_setImplementation(getter, inMemory);
  @try {
    describe(@"Shortcut archives", ^{
      SpectacleShortcutUserDefaultsStorage *storage = [SpectacleShortcutUserDefaultsStorage new];
      [HistoricalArchives() enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *base64, BOOL *stop) {
        defaults.values[name] = [[NSData alloc] initWithBase64EncodedString:base64 options:0];
      }];
      NSArray *expected = @[
        @[@"MoveToLeftHalf", @(kVK_LeftArrow), @(optionKey | cmdKey), @"alt+cmd+left", kSpectacleWindowActionLeftHalf],
        @[@"MoveToRightHalf", @(kVK_RightArrow), @(optionKey | cmdKey), @"alt+cmd+right", kSpectacleWindowActionRightHalf],
        @[@"MakeLarger", @(kVK_RightArrow), @(controlKey | optionKey | shiftKey), @"ctrl+alt+shift+right", kSpectacleWindowActionLarger],
        @[@"UndoLastMove", @(-1), @0, NSNull.null, kSpectacleWindowActionUndo],
        @[@"RedoLastMove", @0, @0, NSNull.null, kSpectacleWindowActionRedo],
        @[@"MoveToCenter", @(kVK_ANSI_A), @(cmdKey), @"cmd+a", kSpectacleWindowActionCenter],
      ];
      [storage storeShortcuts:@[
        [[SpectacleShortcut alloc] initWithShortcutName:@"UndoLastMove" shortcutKeyCode:-1 shortcutModifiers:0],
        [[SpectacleShortcut alloc] initWithShortcutName:@"RedoLastMove" shortcutKeyCode:0 shortcutModifiers:0],
        [[SpectacleShortcut alloc] initWithShortcutName:@"MoveToCenter" shortcutKeyCode:kVK_ANSI_A shortcutModifiers:NSEventModifierFlagCommand]
      ]];
      defaults.values[@"MoveToFullscreen"] = [@"invalid archive" dataUsingEncoding:NSUTF8StringEncoding];
      __block SpectacleShortcut *triggered = nil;
      NSMutableDictionary<NSString *, SpectacleShortcut *> *byName = [NSMutableDictionary dictionary];
      NSArray *loaded = [storage loadShortcutsWithAction:^(SpectacleShortcut *shortcut) { triggered = shortcut; }];
      for (SpectacleShortcut *shortcut in loaded) {
        byName[shortcut.shortcutName] = shortcut;
      }
      it(@"reads valid entries beside corrupt data", ^{
        Check(loaded.count == expected.count && byName.count == expected.count, @"unexpected decoded entries");
      });
      for (NSArray *row in expected) {
        it(row[0], ^{
          SpectacleShortcut *shortcut = byName[row[0]];
          Check([shortcut.shortcutName isEqual:row[0]], @"archived name");
          Check(shortcut.shortcutKeyCode == [row[1] integerValue], @"archived key code");
          Check(shortcut.shortcutModifiers == [row[2] unsignedIntegerValue], @"archived modifiers");
          BOOL cleared = row[3] == NSNull.null;
          Check(shortcut.isClearedShortcut == cleared, @"cleared state");
          Check(cleared ? shortcut.shortcutKeyBinding == nil : [shortcut.shortcutKeyBinding isEqual:row[3]], @"key binding");
          Check([shortcut.windowAction isEqual:row[4]], @"window action");
          triggered = nil;
          [shortcut triggerShortcutAction];
          Check(triggered != nil && triggered == shortcut, @"rebound action received wrong shortcut");
        });
      }
      it(@"ignores an archive whose root is a string", ^{
        defaults.values[@"MakeSmaller"] = [NSKeyedArchiver archivedDataWithRootObject:@"wrong root class"
                                                                 requiringSecureCoding:YES error:NULL];
        Check([storage loadShortcutsWithAction:nil].count == expected.count, @"wrong-class entry accepted");
      });
      NSData *originalLeftHalf = defaults.values[@"MoveToLeftHalf"];
      for (id invalidName in @[NSNull.null, @"", @42]) {
        it([NSString stringWithFormat:@"rejects a missing, empty or numeric legacy name (%@)", invalidName], ^{
          NSData *variant = LegacyLeftHalfVariant(originalLeftHalf, ^(NSMutableDictionary *root, NSMutableArray *objects) {
            if (invalidName == NSNull.null) {
              [root removeObjectForKey:@"name"];
            } else {
              objects[2] = invalidName;
            }
          });
          defaults.values[@"MakeSmaller"] = variant;
          SpectacleShortcut *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:SpectacleShortcut.class
                                                                         fromData:variant error:NULL];
          Check(decoded == nil, @"invalid name survived decoding");
          NSArray *valid = [storage loadShortcutsWithAction:nil];
          Check(valid.count == byName.count &&
                [[NSSet setWithArray:[valid valueForKey:@"shortcutName"]] isEqual:[NSSet setWithArray:byName.allKeys]],
                @"an invalid name changed the surviving shortcuts");
        });
      }
      it(@"preserves a customized historical binding with Cocoa modifiers", ^{
        defaults.values[@"MoveToLeftHalf"] = LegacyLeftHalfVariant(originalLeftHalf,
            ^(NSMutableDictionary *root, NSMutableArray *objects) {
              root[@"keyCode"] = @(kVK_RightArrow);
              root[@"modifiers"] = @(NSEventModifierFlagShift | NSEventModifierFlagControl);
            });
        NSArray *valid = [storage loadShortcutsWithAction:nil];
        NSArray *matches = [valid filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"shortcutName == %@", @"MoveToLeftHalf"]];
        SpectacleShortcut *custom = matches.firstObject;
        Check(matches.count == 1, @"lost or duplicated historical shortcut");
        Check(custom.shortcutKeyCode == kVK_RightArrow && custom.shortcutModifiers == (controlKey | shiftKey),
              @"lost custom key or modifier representation");
        Check([custom.shortcutKeyBinding isEqual:@"ctrl+shift+right"] && [custom.windowAction isEqual:kSpectacleWindowActionLeftHalf],
              @"custom key no longer activates the original action");
      });
    });
  } @finally {
    method_setImplementation(getter, original);
    imp_removeBlock(inMemory);
  }
}

int main(void)
{
  @autoreleasepool {
    TestLayouts();
    TestModifiers();
    TestRecorderDrawing();
    TestArchives();
    printf("arm64: %lu cases, %lu assertions (%lu rectangles), %lu failures\n",
           examples, assertions, rectangles, failures);
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
  }
}
