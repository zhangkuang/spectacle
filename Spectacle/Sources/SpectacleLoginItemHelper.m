#import "SpectacleLoginItemHelper.h"

#import <CoreServices/CoreServices.h>
#import <ServiceManagement/ServiceManagement.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

static OSStatus legacyLoginItem(NSNumber *enabled, BOOL *registered)
{
  LSSharedFileListRef list = LSSharedFileListCreate(NULL, kLSSharedFileListSessionLoginItems, NULL);
  if (!list) {
    return paramErr;
  }
  NSURL *bundleURL = [NSBundle.mainBundle.bundleURL URLByStandardizingPath];
  NSArray *items = CFBridgingRelease(LSSharedFileListCopySnapshot(list, NULL));
  OSStatus status = noErr;
  BOOL found = NO;
  for (id item in items) {
    LSSharedFileListItemRef loginItem = (__bridge LSSharedFileListItemRef)item;
    NSURL *url = CFBridgingRelease(LSSharedFileListItemCopyResolvedURL(loginItem, 0, NULL));
    if ([[url URLByStandardizingPath] isEqual:bundleURL]) {
      found = YES;
      if (enabled && !enabled.boolValue) {
        status = LSSharedFileListItemRemove(list, loginItem);
      }
      break;
    }
  }
  if (enabled.boolValue && !found) {
    LSSharedFileListItemRef item = LSSharedFileListInsertItemURL(list, kLSSharedFileListItemLast,
                                                                 NULL, NULL, (__bridge CFURLRef)bundleURL, NULL, NULL);
    if (item) {
      CFRelease(item);
    } else {
      status = paramErr;
    }
  }
  if (registered) {
    *registered = found;
  }
  CFRelease(list);
  return status;
}

#pragma clang diagnostic pop

@implementation SpectacleLoginItemHelper

+ (BOOL)isLoginItemEnabled
{
  if (@available(macOS 13.0, *)) {
    SMAppServiceStatus status = SMAppService.mainAppService.status;
    return status == SMAppServiceStatusEnabled || status == SMAppServiceStatusRequiresApproval;
  }
  BOOL registered = NO;
  legacyLoginItem(nil, &registered);
  return registered;
}

+ (BOOL)setLoginItemEnabled:(BOOL)enabled error:(NSError **)error
{
  if (@available(macOS 13.0, *)) {
    SMAppService *service = SMAppService.mainAppService;
    if (!enabled) {
      return [service unregisterAndReturnError:error];
    }
    BOOL registered = [service registerAndReturnError:error];
    if (service.status == SMAppServiceStatusRequiresApproval) {
      [SMAppService openSystemSettingsLoginItems];
    }
    return registered;
  }
  OSStatus status = legacyLoginItem(@(enabled), NULL);
  if (status != noErr && error) {
    *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
  }
  return status == noErr;
}

@end
