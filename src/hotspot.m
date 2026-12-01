// hotspot: remembers one iPhone hotspot (its name and Wi-Fi password) and joins it.
//
//   hotspot set            read two lines from standard input, the name then the password, and save them
//   hotspot status         print the saved name; exit 3 if nothing is saved, 6 if the password can't be
//                          read, 7 if the hotspot refused it at the last join
//   hotspot forget         delete the saved hotspot
//   hotspot check [en0]    is the saved hotspot in range? prints secure, open (exit 5) or absent (exit 4)
//   hotspot join [en0]     join it; prints "joined" or one line saying why not
//
// Exit codes: 0 done, 1 failed, 2 bad input, 3 nothing saved, 4 not in range, 5 an open network is
// using the name, 6 the password can't be read (save it again), 7 the hotspot refused the password.
//
// Why this exists: a Mac that shares an Apple Account with the iPhone gets the hotspot password from
// iCloud, and only macOS's own Wi-Fi menu can use that copy. So the password is typed in once and
// kept in the login keychain, in an item only this program may read. It is read from standard
// input and handed straight to macOS's Wi-Fi framework: it is never a command-line argument, never
// printed and never written to a file or a log. macOS never shows a keychain prompt from here: if
// this program may not read the item (after an update changed it), it says so and exits with 6.
#import <Foundation/Foundation.h>
#import <CoreWLAN/CoreWLAN.h>
#import <Security/Security.h>

static NSString *const kService = @"io.github.ahendraatmaja.mac-travel-mode.hotspot";

enum { kDone = 0, kFailed = 1, kBadInput = 2, kNoneSaved = 3, kAbsent = 4, kOpen = 5, kUnreadable = 6, kRefused = 7 };

static BOOL printable(NSString *s) {
    return [s rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}

// A network name is at most 32 bytes; a WPA password is 8 to 63 characters.
static BOOL valid_name(NSString *s) {
    NSUInteger bytes = [s lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    return bytes >= 1 && bytes <= 32 && printable(s);
}

static BOOL valid_password(NSString *s) {
    return s.length >= 8 && s.length <= 63 && printable(s) &&
        [s canBeConvertedToEncoding:NSASCIIStringEncoding];
}

static NSMutableDictionary *item_query(void) {
    return [@{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
               (__bridge id)kSecAttrService: kService } mutableCopy];
}

static NSString *saved_name(void) {
    NSMutableDictionary *q = item_query();
    q[(__bridge id)kSecReturnAttributes] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef out = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) != errSecSuccess) return nil;
    NSDictionary *attrs = CFBridgingRelease(out);
    NSString *name = attrs[(__bridge id)kSecAttrAccount];
    return [name isKindOfClass:[NSString class]] && valid_name(name) ? name : nil;
}

static NSString *saved_password(void) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    SecKeychainSetUserInteractionAllowed(false);   // fail instead of showing a prompt nobody may be there to answer
#pragma clang diagnostic pop
    NSMutableDictionary *q = item_query();
    q[(__bridge id)kSecReturnData] = @YES;
    q[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef out = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) != errSecSuccess) return nil;
    NSData *data = CFBridgingRelease(out);
    NSString *pw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return pw && valid_password(pw) ? pw : nil;
}

// An empty file that says "the hotspot refused the saved password at the last join", so the app can
// say so instead of failing quietly. It goes when a join works or the hotspot is saved again.
static NSString *refused_path(void) {
    return [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/Travel Mode/hotspot-refused"];
}

static BOOL was_refused(void) {
    return [NSFileManager.defaultManager fileExistsAtPath:refused_path()];
}

static void set_refused(BOOL refused) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *path = refused_path();
    if (!refused) { [fm removeItemAtPath:path error:NULL]; return; }
    [fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createFileAtPath:path contents:[NSData data] attributes:nil];
}

static int cmd_forget(void) {
    set_refused(NO);
    for (int i = 0; i < 5; i++) {   // more than one only if something else added an item under our name
        OSStatus s = SecItemDelete((__bridge CFDictionaryRef)item_query());
        if (s == errSecItemNotFound) return kDone;
        if (s == errSecSuccess) continue;
        // An item saved by an earlier build of this program isn't ours to delete (-25244). macOS's
        // own keychain tool may delete it, and needs only the item's fixed name to do so.
        NSTask *task = [NSTask new];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/security"];
        task.arguments = @[@"delete-generic-password", @"-s", kService];
        task.standardInput = NSFileHandle.fileHandleWithNullDevice;
        task.standardOutput = NSFileHandle.fileHandleWithNullDevice;
        task.standardError = NSFileHandle.fileHandleWithNullDevice;
        if (![task launchAndReturnError:NULL]) return kFailed;
        [task waitUntilExit];
        if (task.terminationStatus != 0) return kFailed;
    }
    return saved_name() ? kFailed : kDone;
}

static int cmd_set(void) {
    NSData *input = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
    NSString *text = [[NSString alloc] initWithData:input encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *lines = [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (lines.count < 2) { printf("Give the hotspot name and its password.\n"); return kBadInput; }
    NSString *name = lines[0], *pw = lines[1];
    if (!valid_name(name)) { printf("That doesn't look like a hotspot name.\n"); return kBadInput; }
    if (!valid_password(pw)) { printf("A hotspot password has 8 to 63 letters, digits or symbols.\n"); return kBadInput; }

    if (cmd_forget() != kDone) { printf("Couldn't replace the saved hotspot.\n"); return kFailed; }
    NSDictionary *add = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kService,
        (__bridge id)kSecAttrAccount: name,
        (__bridge id)kSecAttrLabel: @"Travel Mode hotspot",
        (__bridge id)kSecAttrDescription: @"Personal Hotspot password",
        (__bridge id)kSecValueData: [pw dataUsingEncoding:NSUTF8StringEncoding],
    };
    OSStatus s = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    if (s != errSecSuccess) { printf("Couldn't save to your keychain (error %d).\n", (int)s); return kFailed; }
    return kDone;
}

// Not in CoreWLAN's public headers; used only if this macOS still has them (see named()).
@interface CWNetwork (TravelModeScanRecord)
- (NSDictionary *)scanRecord;
- (instancetype)initWithScanRecord:(NSDictionary *)record;
@end

// macOS strips the name out of scan results for programs without Location Services, and then
// refuses to join a network that has no name (error -3900). We asked for this exact name and the
// scan returned only its matches, so put the name back into our copy of the result.
static CWNetwork *named(CWNetwork *net, NSString *name) {
    if (net.ssid.length > 0) return net;
    if (![net respondsToSelector:@selector(scanRecord)] ||
        ![CWNetwork instancesRespondToSelector:@selector(initWithScanRecord:)]) return net;
    NSDictionary *record = [net scanRecord];
    if (![record isKindOfClass:[NSDictionary class]]) return net;
    NSMutableDictionary *fixed = [record mutableCopy];
    fixed[@"SSID_STR"] = name;
    fixed[@"SSID"] = [name dataUsingEncoding:NSUTF8StringEncoding];
    CWNetwork *again = [[CWNetwork alloc] initWithScanRecord:fixed];
    return [again.ssid isEqualToString:name] ? again : net;
}

// The networks in range that use the saved name. macOS hides their names from programs without
// Location Services, but a scan for one given name still returns only the matches.
static int find(NSString *iface, NSString *name, CWInterface **wifiOut, CWNetwork **best) {
    CWWiFiClient *client = [CWWiFiClient sharedWiFiClient];
    CWInterface *wifi = iface ? [client interfaceWithName:iface] : [client interface];
    if (!wifi) return kFailed;
    NSError *err = nil;
    NSSet<CWNetwork *> *nets = [wifi scanForNetworksWithName:name includeHidden:NO error:&err];
    if (!nets) return kFailed;
    if (nets.count == 0) return kAbsent;
    CWNetwork *pick = nil;
    for (CWNetwork *n in nets) {
        BOOL personal = [n supportsSecurity:kCWSecurityWPAPersonal] || [n supportsSecurity:kCWSecurityWPAPersonalMixed] ||
                        [n supportsSecurity:kCWSecurityWPA2Personal] || [n supportsSecurity:kCWSecurityPersonal] ||
                        [n supportsSecurity:kCWSecurityWPA3Personal] || [n supportsSecurity:kCWSecurityWPA3Transition];
        BOOL open = [n supportsSecurity:kCWSecurityNone] || [n supportsSecurity:kCWSecurityOWE] ||
                    [n supportsSecurity:kCWSecurityOWETransition] || [n supportsSecurity:kCWSecurityWEP] ||
                    [n supportsSecurity:kCWSecurityDynamicWEP];
        // An iPhone hotspot always has a password. Anything else using its name is a lookalike.
        if (open || !personal) return kOpen;
        if (!pick || n.rssiValue > pick.rssiValue) pick = n;
    }
    if (wifiOut) *wifiOut = wifi;
    if (best) *best = named(pick, name);
    return kDone;
}

static int cmd_check(NSString *iface) {
    NSString *name = saved_name();
    if (!name) return kNoneSaved;
    int r = find(iface, name, NULL, NULL);
    if (r == kDone) printf("secure\n");
    else if (r == kOpen) printf("open\n");
    else if (r == kAbsent) printf("absent\n");
    return r;
}

static int cmd_join(NSString *iface) {
    NSString *name = saved_name();
    if (!name) { printf("No hotspot saved.\n"); return kNoneSaved; }
    NSString *pw = saved_password();
    if (!pw) { printf("The saved password can't be read. Save the hotspot again.\n"); return kUnreadable; }

    CWInterface *wifi = nil;
    CWNetwork *net = nil;
    int r = find(iface, name, &wifi, &net);
    if (r == kAbsent) { [NSThread sleepForTimeInterval:2]; r = find(iface, name, &wifi, &net); }   // Wi-Fi may have just woken up
    if (r == kAbsent) { printf("%s isn't in range.\n", name.UTF8String); return r; }
    if (r == kOpen) { printf("Not joining %s: a network without a password is using that name.\n", name.UTF8String); return r; }
    if (r != kDone) { printf("Couldn't look for %s.\n", name.UTF8String); return r; }

    NSError *err = nil;
    if ([wifi associateToNetwork:net password:pw error:&err]) { set_refused(NO); printf("joined\n"); return kDone; }
    // A wrong password on an iPhone hotspot (WPA3) ends as -3912 after about 4 seconds: the two
    // sides can't complete the password check. Seen on macOS 26.
    if (err.code == -3912) {
        set_refused(YES);
        printf("%s refused the saved password. Enter it again in Travel Mode.\n", name.UTF8String);
        return kRefused;
    }
    printf("Couldn't join %s (error %ld). If its password changed, save the hotspot again.\n",
           name.UTF8String, (long)err.code);
    return kFailed;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *cmd = argc > 1 ? @(argv[1]) : @"";
        NSString *iface = argc > 2 ? @(argv[2]) : nil;
        if ([cmd isEqualToString:@"set"]) return cmd_set();
        if ([cmd isEqualToString:@"forget"]) return cmd_forget();
        if ([cmd isEqualToString:@"status"]) {
            NSString *name = saved_name();
            if (!name) return kNoneSaved;
            printf("%s\n", name.UTF8String);
            if (!saved_password()) return kUnreadable;
            return was_refused() ? kRefused : kDone;
        }
        if ([cmd isEqualToString:@"check"]) return cmd_check(iface);
        if ([cmd isEqualToString:@"join"]) return cmd_join(iface);
        return kBadInput;
    }
}
