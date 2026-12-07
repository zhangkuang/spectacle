#import "SpectacleShortcutManager.h"

#import <Carbon/Carbon.h>

#import "SpectacleShortcutHolder.h"
#import "SpectacleShortcut.h"
#import "SpectacleShortcutStorage.h"

static EventHotKeyID currentShortcutID = {
  .signature = 'ZERO',
  .id = 0
};

@implementation SpectacleShortcutManager
{
  id<SpectacleShortcutStorage> _shortcutStorage;
  NSMutableDictionary<NSString *, SpectacleShortcutHolder *> *_registeredShortcutsByName;
  BOOL _areShorcutsEnabled;
}

- (instancetype)initWithShortcutStorage:(id<SpectacleShortcutStorage>)shortcutStorage
{
  if (self = [super init]) {
    _shortcutStorage = shortcutStorage;
    _registeredShortcutsByName = [NSMutableDictionary new];
    _areShorcutsEnabled = YES;
    [self installApplicationEventHandler];
  }
  return self;
}

- (void)manageShortcuts:(NSArray<SpectacleShortcut *> *)shortcuts
{
  for (SpectacleShortcut *shortcut in shortcuts) {
    NSString *shortcutName = shortcut.shortcutName;
    SpectacleShortcutHolder *shortcutHolder = _registeredShortcutsByName[shortcutName];
    if (shortcutHolder) {
      NSLog(@"Unable to add shortcut %@ as it already exists.", shortcutName);
      continue;
    }
    currentShortcutID.id = ++currentShortcutID.id;
    shortcutHolder = [[SpectacleShortcutHolder alloc] initWithShortcutID:currentShortcutID shortcut:shortcut];
    _registeredShortcutsByName[shortcutName] = _areShorcutsEnabled ? [self registerEventHotKey:shortcutHolder options:kEventHotKeyNoOptions] : shortcutHolder;
  }
  [self storeShortcuts];
}

- (void)updateShortcut:(SpectacleShortcut *)shortcut
{
  NSString *shortcutName = shortcut.shortcutName;
  SpectacleShortcutHolder *shortcutHolder = _registeredShortcutsByName[shortcutName];
  if (!shortcutHolder) {
    NSLog(@"Unable to update shortcut %@ as it does not exists.", shortcutName);
    return;
  }
  if (shortcut.isClearedShortcut) {
    return;
  }
  SpectacleShortcutAction action = shortcut.shortcutAction ?: shortcutHolder.shortcut.shortcutAction;
  SpectacleShortcut *replacement = [shortcut copyWithShortcutAction:action];
  if ([shortcut isEqualToShortcut:shortcutHolder.shortcut] && shortcutHolder.shortcutRef) {
    _registeredShortcutsByName[shortcutName] = [shortcutHolder copyWithShortcut:replacement];
    return;
  }
  if (![shortcut isEqualToShortcut:shortcutHolder.shortcut]) {
    SpectacleShortcutHolder *probe = [[SpectacleShortcutHolder alloc] initWithShortcutID:(EventHotKeyID){0} shortcut:replacement];
    probe = [self registerEventHotKey:probe options:kEventHotKeyExclusive];
    if (!probe.shortcutRef || ![self unregisterEventHotKey:probe]) {
      return;
    }
  }
  if (![self unregisterEventHotKey:shortcutHolder]) {
    return;
  }
  SpectacleShortcutHolder *updatedHolder = [[SpectacleShortcutHolder alloc] initWithShortcutID:shortcutHolder.shortcutID
                                                                                      shortcut:replacement];
  if (_areShorcutsEnabled) {
    updatedHolder = [self registerEventHotKey:updatedHolder options:kEventHotKeyNoOptions];
    if (!updatedHolder.shortcutRef) {
      SpectacleShortcutHolder *previous = [shortcutHolder copyWithShortcutRef:NULL];
      _registeredShortcutsByName[shortcutName] = [self registerEventHotKey:previous options:kEventHotKeyNoOptions];
      return;
    }
  }
  _registeredShortcutsByName[shortcutName] = updatedHolder;
  [self storeShortcuts];
}

- (void)updateShortcuts:(NSArray<SpectacleShortcut *> *)shortcuts
{
  for (SpectacleShortcut *shortcut in shortcuts) {
    [self updateShortcut:shortcut];
  }
}

- (void)clearShortcut:(SpectacleShortcut *)shortcut
{
  NSString *shortcutName = shortcut.shortcutName;
  SpectacleShortcutHolder *shortcutHolder = _registeredShortcutsByName[shortcutName];
  if (!shortcutHolder) {
    NSLog(@"Unable to clear shortcut %@ as it does not exists.", shortcutName);
    return;
  }
  if (![self unregisterEventHotKey:shortcutHolder]) {
    return;
  }
  _registeredShortcutsByName[shortcutName] = [shortcutHolder copyWithClearedShortcut];
  [self storeShortcuts];
}

- (NSArray<SpectacleShortcut *> *)shortcuts
{
  NSMutableArray<SpectacleShortcut *> *shortcuts = [NSMutableArray new];
  for (SpectacleShortcutHolder *shortcutHolder in _registeredShortcutsByName.allValues) {
    [shortcuts addObject:shortcutHolder.shortcut];
  }
  return shortcuts;
}

- (SpectacleShortcut *)shortcutForShortcutName:(NSString *)shortcutName
{
  SpectacleShortcutHolder *shortcutHolder = _registeredShortcutsByName[shortcutName];
  SpectacleShortcut *shortcut = shortcutHolder.shortcut;
  if (shortcut.isClearedShortcut) {
    return nil;
  }
  return shortcut;
}

- (BOOL)doesShortcutExist:(SpectacleShortcut *)shortcut
{
  for (SpectacleShortcutHolder *shortcutHolder in _registeredShortcutsByName.allValues) {
    if ([shortcutHolder.shortcut isEqualToShortcut:shortcut]) {
      return YES;
    }
  }
  return NO;
}

- (void)registerShortcuts
{
  for (SpectacleShortcutHolder *shortcutHolder in _registeredShortcutsByName.allValues) {
    _registeredShortcutsByName[shortcutHolder.shortcut.shortcutName] = [self registerEventHotKey:shortcutHolder options:kEventHotKeyNoOptions];
  }
  _areShorcutsEnabled = YES;
}

- (void)unregisterShortcuts
{
  if (!_areShorcutsEnabled) {
    return;
  }
  for (SpectacleShortcutHolder *shortcutHolder in _registeredShortcutsByName.allValues) {
    if (shortcutHolder.shortcutRef && [self unregisterEventHotKey:shortcutHolder]) {
      _registeredShortcutsByName[shortcutHolder.shortcut.shortcutName] = [shortcutHolder copyWithShortcutRef:NULL];
    }
  }
  _areShorcutsEnabled = NO;
}

- (void)installApplicationEventHandler
{
  EventTypeSpec typeSpec;
  typeSpec.eventClass = kEventClassKeyboard;
  typeSpec.eventKind = kEventHotKeyPressed;
  InstallApplicationEventHandler(&hotKeyEventHandler, 1, &typeSpec, (__bridge void*)self, NULL);
}

- (void)storeShortcuts
{
  [_shortcutStorage storeShortcuts:self.shortcuts];
}

- (SpectacleShortcut *)shortcutForShortcutID:(EventHotKeyID)shortcutID
{
  for (SpectacleShortcutHolder *shortcut in _registeredShortcutsByName.allValues) {
    if (_areShorcutsEnabled && shortcut.shortcutRef && shortcut.shortcutID.signature == shortcutID.signature
        && shortcut.shortcutID.id == shortcutID.id) {
      return shortcut.shortcut;
    }
  }
  return nil;
}

- (SpectacleShortcutHolder *)registerEventHotKey:(SpectacleShortcutHolder *)shortcutHolder options:(OptionBits)options
{
  SpectacleShortcut *shortcut = shortcutHolder.shortcut;
  if (shortcut.isClearedShortcut || shortcutHolder.shortcutRef) {
    return shortcutHolder;
  }
  EventHotKeyRef shortcutRef;
  OSStatus err;
  err = RegisterEventHotKey((unsigned int)shortcut.shortcutKeyCode,
                            (unsigned int)shortcut.shortcutModifiers,
                            shortcutHolder.shortcutID,
                            GetEventDispatcherTarget(),
                            options,
                            &shortcutRef);
  if (err) {
    NSLog(@"Unable to register shortcut %@ (error code %d).", shortcut.shortcutName, err);
    return shortcutHolder;
  }
  return [shortcutHolder copyWithShortcutRef:shortcutRef];
}

- (BOOL)unregisterEventHotKey:(SpectacleShortcutHolder *)shortcutHolder
{
  NSString *shortcutName = shortcutHolder.shortcut.shortcutName;
  EventHotKeyRef shortcutRef = shortcutHolder.shortcutRef;
  OSStatus err;
  if (shortcutRef) {
    err = UnregisterEventHotKey(shortcutRef);
    if (err) {
      NSLog(@"Received the following error code when unregistering shortcut %@: %d", shortcutName, err);
      return NO;
    }
  }
  return YES;
}

- (OSStatus)handleHotKeyEvent:(EventRef)event
{
  SpectacleShortcut *shortcut;
  EventHotKeyID shortcutID;
  OSStatus err = GetEventParameter(event,
                                   kEventParamDirectObject,
                                   typeEventHotKeyID,
                                   NULL,
                                   sizeof(EventHotKeyID),
                                   NULL,
                                   &shortcutID);
  if (err) {
    return err;
  }
  shortcut = [self shortcutForShortcutID:shortcutID];
  if (!shortcut) {
    NSLog(@"Unable to handle event for shortcut with handle %d, the registered shortcut does not exist.", shortcutID.id);
  }
  switch (GetEventKind(event)) {
    case kEventHotKeyPressed:
      [shortcut triggerShortcutAction];
      break;
    default:
      break;
  }
  return noErr;
}

OSStatus hotKeyEventHandler(EventHandlerCallRef handlerCall, EventRef event, void *shortcutManager)
{
  return [(__bridge SpectacleShortcutManager *)shortcutManager handleHotKeyEvent:event];
}

@end
