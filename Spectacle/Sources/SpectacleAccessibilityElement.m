#import "SpectacleAccessibilityElement.h"

#import <AppKit/AppKit.h>

@implementation SpectacleAccessibilityElement
{
  AXUIElementRef _underlyingElement;
}

- (instancetype)init
{
  if (self = [super init]) {
    _underlyingElement = NULL;
  }

  return self;
}

+ (SpectacleAccessibilityElement *)frontmostApplicationElement
{
  NSRunningApplication *frontmostApplication = [NSWorkspace sharedWorkspace].frontmostApplication;
  SpectacleAccessibilityElement *frontmostApplicationElement = [SpectacleAccessibilityElement new];
  AXUIElementRef underlyingElement = AXUIElementCreateApplication(frontmostApplication.processIdentifier);
  frontmostApplicationElement.underlyingElement = underlyingElement;
  CFRelease(underlyingElement);
  return frontmostApplicationElement;
}

+ (SpectacleAccessibilityElement *)frontmostWindowElement
{
  SpectacleAccessibilityElement *frontmostApplicationElement = [SpectacleAccessibilityElement frontmostApplicationElement];
  SpectacleAccessibilityElement *frontmostWindowElement = nil;
  if (frontmostApplicationElement) {
    frontmostWindowElement = [frontmostApplicationElement elementWithAttribute:kAXFocusedWindowAttribute];
    if (!frontmostWindowElement) {
      NSLog(@"Invalid accessibility element provided, unable to determine the size and position of the window.");
    }
  } else {
    NSLog(@"Failed to find the application that currently has focus.");
  }
  return frontmostWindowElement;
}

- (CFTypeRef)copyAttribute:(CFStringRef)attribute ofType:(CFTypeID)type
{
  if (!_underlyingElement) {
    return NULL;
  }
  CFTypeRef value = NULL;
  AXError result = AXUIElementCopyAttributeValue(_underlyingElement, attribute, &value);
  if (result == kAXErrorSuccess && value && CFGetTypeID(value) == type) {
    return value;
  }
  if (value) {
    CFRelease(value);
  }
  NSLog(@"Unable to read the expected value for attribute %@ (AX error %d).", attribute, result);
  return NULL;
}

- (SpectacleAccessibilityElement *)elementWithAttribute:(CFStringRef)attribute
{
  AXUIElementRef underlyingElement = [self copyAttribute:attribute ofType:AXUIElementGetTypeID()];
  if (!underlyingElement) {
    return nil;
  }
  SpectacleAccessibilityElement *newElement = [SpectacleAccessibilityElement new];
  newElement.underlyingElement = underlyingElement;
  CFRelease(underlyingElement);
  return newElement;
}

- (NSString *)stringValueOfAttribute:(CFStringRef)attribute
{
  return CFBridgingRelease([self copyAttribute:attribute ofType:CFStringGetTypeID()]);
}

- (AXValueRef)valueOfAttribute:(CFStringRef)attribute type:(AXValueType)type
{
  AXValueRef value = [self copyAttribute:attribute ofType:AXValueGetTypeID()];
  if (value && AXValueGetType(value) != type) {
    CFRelease(value);
    return NULL;
  }
  return value;
}

- (void)setValue:(AXValueRef)value forAttribute:(CFStringRef)attribute
{
  AXError result = AXUIElementSetAttributeValue(_underlyingElement, attribute, (CFTypeRef *)value);
  if (result != kAXErrorSuccess) {
    NSLog(@"There was a problem setting the value of the specified attribute: %@ (error code %d)", attribute, result);
  }
}

- (CGRect)rectOfElement
{
  CGRect result = CGRectNull;
  AXValueRef positionValue = [self valueOfAttribute:kAXPositionAttribute type:kAXValueCGPointType];
  if (!positionValue) {
    return CGRectNull;
  }
  AXValueRef sizeValue = [self valueOfAttribute:kAXSizeAttribute type:kAXValueCGSizeType];
  CGPoint position;
  CGSize size;
  if (sizeValue && AXValueGetValue(positionValue, kAXValueCGPointType, &position)
      && AXValueGetValue(sizeValue, kAXValueCGSizeType, &size)) {
    result = CGRectMake(position.x, position.y, size.width, size.height);
  }
  CFRelease(positionValue);
  if (sizeValue) {
    CFRelease(sizeValue);
  }
  return result;
}

- (void)setRectOfElement:(CGRect)rect
{
  AXValueRef positionRef;
  AXValueRef sizeRef;
  positionRef = AXValueCreate(kAXValueCGPointType, (const void *)&rect.origin);
  sizeRef = AXValueCreate(kAXValueCGSizeType, (const void *)&rect.size);
  [self setValue:sizeRef forAttribute:kAXSizeAttribute];
  [self setValue:positionRef forAttribute:kAXPositionAttribute];
  [self setValue:sizeRef forAttribute:kAXSizeAttribute];
  CFRelease(positionRef);
  CFRelease(sizeRef);
}

+ (CGRect)normalizeCoordinatesOfRect:(CGRect)rect frameOfScreen:(CGRect)frameOfScreen
{
  CGRect frameOfScreenWithMenuBar = [[[NSScreen screens] objectAtIndex:0] frame];
  rect.origin.y = frameOfScreen.size.height - NSMaxY(rect) + (frameOfScreenWithMenuBar.size.height - frameOfScreen.size.height);
  return rect;
}

- (BOOL)isSheet
{
  return [[self stringValueOfAttribute:kAXRoleAttribute] isEqualToString:(__bridge NSString *)kAXSheetRole];
}

- (BOOL)isSystemDialog
{
  return [[self stringValueOfAttribute:kAXSubroleAttribute] isEqualToString:(__bridge NSString *)kAXSystemDialogSubrole];
}

- (void)dealloc
{
  if (_underlyingElement != NULL) {
    CFRelease(_underlyingElement);
  }
}

- (void)setUnderlyingElement:(AXUIElementRef)underlyingElement
{
  if (_underlyingElement != NULL) {
    CFRelease(_underlyingElement);
  }
  _underlyingElement = CFRetain(underlyingElement);
}

@end
