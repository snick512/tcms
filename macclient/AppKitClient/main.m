#import <Cocoa/Cocoa.h>
#import <AVKit/AVKit.h>

static NSString * const TCMSMacClientVersion = @"2026.7.8.4-alpha";

static NSString *TCMSString(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value respondsToSelector:@selector(stringValue)]) {
        return [value stringValue];
    }
    return @"";
}

static NSArray *TCMSTagsFromString(NSString *value) {
    NSMutableArray *tags = [NSMutableArray array];
    for (NSString *part in [value componentsSeparatedByString:@","]) {
        NSString *tag = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (tag.length > 0) {
            [tags addObject:tag];
        }
    }
    return tags;
}

static NSString *TCMSJoinTags(id value) {
    if ([value isKindOfClass:[NSArray class]]) {
        return [(NSArray *)value componentsJoinedByString:@", "];
    }
    return TCMSString(value);
}

static BOOL TCMSNumberIsBool(NSNumber *number) {
    return number && CFGetTypeID((__bridge CFTypeRef)number) == CFBooleanGetTypeID();
}

static NSString *TCMSJSONString(id value) {
    if (!value || ![NSJSONSerialization isValidJSONObject:value]) {
        return @"";
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingPrettyPrinted error:nil];
    if (!data) {
        return @"";
    }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

static id TCMSDeepMutableCopy(id value) {
    if ([value isKindOfClass:[NSDictionary class]]) {
        NSMutableDictionary *copy = [NSMutableDictionary dictionary];
        [(NSDictionary *)value enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
            copy[key] = TCMSDeepMutableCopy(obj);
        }];
        return copy;
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *copy = [NSMutableArray array];
        for (id obj in (NSArray *)value) {
            [copy addObject:TCMSDeepMutableCopy(obj)];
        }
        return copy;
    }
    return value ?: [NSNull null];
}

static NSString *TCMSMarkdownCompareString(NSString *value) {
    NSString *normalized = [TCMSString(value) stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    while ([normalized hasSuffix:@"\n"]) {
        normalized = [normalized substringToIndex:normalized.length - 1];
    }
    return normalized;
}

static NSString *TCMSFormatBytes(id value) {
    long long bytes = 0;
    if ([value respondsToSelector:@selector(longLongValue)]) {
        bytes = [value longLongValue];
    }
    if (bytes <= 0) {
        return @"";
    }

    NSArray *units = @[@"B", @"KB", @"MB", @"GB", @"TB"];
    double amount = (double)bytes;
    NSUInteger unitIndex = 0;
    while (amount >= 1024.0 && unitIndex + 1 < units.count) {
        amount /= 1024.0;
        unitIndex++;
    }

    return unitIndex == 0
        ? [NSString stringWithFormat:@"%lld %@", bytes, units[unitIndex]]
        : [NSString stringWithFormat:@"%.1f %@", amount, units[unitIndex]];
}

static void TCMSSetAccessibility(NSView *view, NSString *label, NSString *help) {
    if (!view) {
        return;
    }
    if (label.length > 0) {
        [view setAccessibilityLabel:label];
    }
    if (help.length > 0) {
        [view setAccessibilityHelp:help];
    }
}

static void TCMSSetAccessibilityValue(NSView *view, NSString *value) {
    if (!view) {
        return;
    }
    [view setAccessibilityValue:value ?: @""];
}

@interface TCMSMarkdownTextView : NSTextView
@end

@implementation TCMSMarkdownTextView
- (void)insertTab:(id)sender {
    [self.window selectNextKeyView:self];
}
- (void)insertBacktab:(id)sender {
    [self.window selectPreviousKeyView:self];
}
@end

@interface TCMSTableView : NSTableView
@end

@implementation TCMSTableView
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger row = [self rowAtPoint:point];
    if (row >= 0) {
        [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];
    } else {
        return nil;
    }
    return [super menuForEvent:event];
}
@end

@interface TCMSAPIClient : NSObject
@property (nonatomic, copy) NSString *baseURLString;
@property (nonatomic, copy) NSString *username;
@property (nonatomic, copy) NSString *password;
@property (nonatomic, copy) NSString *draftViewKey;
- (NSURL *)absoluteURLForPath:(NSString *)path;
- (void)requestAction:(NSString *)action query:(NSDictionary *)query method:(NSString *)method body:(NSDictionary *)body completion:(void (^)(NSDictionary *, NSError *))completion;
- (void)uploadFile:(NSURL *)fileURL completion:(void (^)(NSDictionary *, NSError *))completion;
@end

@implementation TCMSAPIClient

- (NSURL *)endpointURL {
    NSURL *base = [NSURL URLWithString:self.baseURLString ?: @""];
    if (!base) {
        return nil;
    }
    if ([[base.lastPathComponent lowercaseString] isEqualToString:@"api.php"]) {
        return base;
    }
    return [base URLByAppendingPathComponent:@"api.php"];
}

- (NSURL *)absoluteURLForPath:(NSString *)path {
    NSString *rawPath = TCMSString(path);
    if (rawPath.length == 0) {
        return nil;
    }

    NSURL *directURL = [NSURL URLWithString:rawPath];
    if (directURL.scheme.length > 0) {
        return directURL;
    }

    NSURL *base = [NSURL URLWithString:self.baseURLString ?: @""];
    if (!base) {
        return nil;
    }

    NSURLComponents *relative = [NSURLComponents componentsWithString:rawPath];
    NSString *relativePath = relative.path.length > 0 ? relative.path : rawPath;
    if ([rawPath hasPrefix:@"/"]) {
        NSURLComponents *components = [NSURLComponents componentsWithURL:base resolvingAgainstBaseURL:NO];
        components.path = relativePath;
        components.percentEncodedQuery = relative.percentEncodedQuery;
        components.percentEncodedFragment = relative.percentEncodedFragment;
        return components.URL;
    }

    NSURL *siteBase = [[base.lastPathComponent lowercaseString] isEqualToString:@"api.php"] ? [base URLByDeletingLastPathComponent] : base;
    NSURLComponents *components = [NSURLComponents componentsWithURL:siteBase resolvingAgainstBaseURL:NO];
    NSString *basePath = components.path ?: @"";
    if (basePath.length == 0 || [basePath isEqualToString:@"/"]) {
        components.path = [@"/" stringByAppendingString:relativePath];
    } else if ([basePath hasSuffix:@"/"]) {
        components.path = [basePath stringByAppendingString:relativePath];
    } else {
        components.path = [basePath stringByAppendingFormat:@"/%@", relativePath];
    }
    components.percentEncodedQuery = relative.percentEncodedQuery;
    components.percentEncodedFragment = relative.percentEncodedFragment;
    return components.URL;
}

- (NSURL *)URLForAction:(NSString *)action query:(NSDictionary *)query {
    NSURL *endpoint = [self endpointURL];
    if (!endpoint) {
        return nil;
    }
    NSURLComponents *components = [NSURLComponents componentsWithURL:endpoint resolvingAgainstBaseURL:NO];
    NSMutableArray *items = [NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"action" value:action]];
    for (NSString *key in query) {
        [items addObject:[NSURLQueryItem queryItemWithName:key value:TCMSString(query[key])]];
    }
    components.queryItems = items;
    return components.URL;
}

- (NSMutableURLRequest *)requestForAction:(NSString *)action query:(NSDictionary *)query method:(NSString *)method {
    NSURL *url = [self URLForAction:action query:query ?: @{}];
    if (!url) {
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:30];
    request.HTTPMethod = method;
    [request setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    NSString *raw = [NSString stringWithFormat:@"%@:%@", self.username ?: @"", self.password ?: @""];
    NSString *encoded = [[raw dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    [request setValue:[@"Basic " stringByAppendingString:encoded] forHTTPHeaderField:@"Authorization"];

    return request;
}

- (void)requestAction:(NSString *)action query:(NSDictionary *)query method:(NSString *)method body:(NSDictionary *)body completion:(void (^)(NSDictionary *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForAction:action query:query method:method ?: @"GET"];
    if (!request) {
        NSError *error = [NSError errorWithDomain:@"TCMSAPI" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid TCMS URL."}];
        completion(nil, error);
        return;
    }

    if (body) {
        NSError *jsonError = nil;
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:&jsonError];
        if (!request.HTTPBody) {
            NSError *error = [NSError errorWithDomain:@"TCMSAPI" code:3 userInfo:@{NSLocalizedDescriptionKey: jsonError.localizedDescription ?: @"Unable to encode JSON request body."}];
            completion(nil, error);
            return;
        }
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }

    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self finishWithData:data response:response error:error completion:completion];
    }] resume];
}

- (void)uploadFile:(NSURL *)fileURL completion:(void (^)(NSDictionary *, NSError *))completion {
    NSMutableURLRequest *request = [self requestForAction:@"media.upload" query:@{} method:@"POST"];
    if (!request) {
        NSError *error = [NSError errorWithDomain:@"TCMSAPI" code:1 userInfo:@{NSLocalizedDescriptionKey: @"Invalid TCMS URL."}];
        completion(nil, error);
        return;
    }

    NSData *fileData = [NSData dataWithContentsOfURL:fileURL];
    if (!fileData) {
        NSError *error = [NSError errorWithDomain:@"TCMSAPI" code:2 userInfo:@{NSLocalizedDescriptionKey: @"Unable to read selected file."}];
        completion(nil, error);
        return;
    }

    NSString *boundary = [@"TCMSBoundary-" stringByAppendingString:NSUUID.UUID.UUIDString];
    NSMutableData *body = [NSMutableData data];
    NSString *header = [NSString stringWithFormat:@"--%@\r\nContent-Disposition: form-data; name=\"file\"; filename=\"%@\"\r\nContent-Type: application/octet-stream\r\n\r\n", boundary, fileURL.lastPathComponent];
    [body appendData:[header dataUsingEncoding:NSUTF8StringEncoding]];
    [body appendData:fileData];
    [body appendData:[[NSString stringWithFormat:@"\r\n--%@--\r\n", boundary] dataUsingEncoding:NSUTF8StringEncoding]];

    [request setValue:[@"multipart/form-data; boundary=" stringByAppendingString:boundary] forHTTPHeaderField:@"Content-Type"];
    [[[NSURLSession sharedSession] uploadTaskWithRequest:request fromData:body completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self finishWithData:data response:response error:error completion:completion];
    }] resume];
}

- (void)finishWithData:(NSData *)data response:(NSURLResponse *)response error:(NSError *)error completion:(void (^)(NSDictionary *, NSError *))completion {
    if (error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, error);
        });
        return;
    }

    NSDictionary *json = data.length > 0 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : @{};
    NSInteger status = [(NSHTTPURLResponse *)response statusCode];
    if (status < 200 || status >= 300) {
        NSString *message = TCMSString(json[@"error"]);
        if (message.length == 0) {
            message = [NSString stringWithFormat:@"HTTP %ld", (long)status];
        }
        NSError *apiError = [NSError errorWithDomain:@"TCMSAPI" code:status userInfo:@{NSLocalizedDescriptionKey: message}];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(json, apiError);
        });
        return;
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        completion(json ?: @{}, nil);
    });
}

@end

@interface TCMSAppDelegate : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSTextViewDelegate, NSMenuItemValidation>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) NSView *workspace;
@property (nonatomic, strong) NSTextField *statusLabel;
@property (nonatomic, strong) NSTextField *versionStatusLabel;
@property (nonatomic, strong) NSTableView *tableView;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *tableItems;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *allTableItems;
@property (nonatomic, strong) NSMutableDictionary *editorItem;
@property (nonatomic, copy) NSString *editorMarkdown;
@property (nonatomic, copy) NSString *originalSlug;
@property (nonatomic, copy) NSString *section;
@property (nonatomic, copy) NSString *connectedCMSVersion;
@property (nonatomic, copy) NSString *activeHomepageSlug;
@property (nonatomic, assign) BOOL dirty;
@property (nonatomic, assign) NSInteger contentListPage;
@property (nonatomic, assign) NSInteger contentListPerPage;
@property (nonatomic, strong) NSTimer *autosaveTimer;
@property (nonatomic, strong) TCMSAPIClient *client;

@property (nonatomic, strong) NSTextField *siteField;
@property (nonatomic, strong) NSTextField *usernameField;
@property (nonatomic, strong) NSSecureTextField *passwordField;
@property (nonatomic, strong) NSSecureTextField *draftViewKeyField;
@property (nonatomic, strong) NSTextField *autosaveField;
@property (nonatomic, strong) NSButton *remoteAutosaveButton;
@property (nonatomic, strong) NSScrollView *siteSettingsScrollView;
@property (nonatomic, strong) NSView *siteSettingsDocumentView;
@property (nonatomic, strong) NSTextView *siteRawTextView;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSControl *> *siteSettingControls;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *siteSettingTypes;
@property (nonatomic, strong) NSArray<NSView *> *siteSettingTabStops;
@property (nonatomic, strong) NSMutableDictionary *siteSettingsDraft;
@property (nonatomic, strong) NSPopUpButton *siteSocialKeyPopup;
@property (nonatomic, strong) NSTextField *siteSocialKeyField;
@property (nonatomic, strong) NSTextField *siteSocialLabelField;
@property (nonatomic, strong) NSTextField *siteSocialURLField;
@property (nonatomic, strong) NSButton *siteSocialAddButton;
@property (nonatomic, strong) NSButton *siteSocialRemoveButton;
@property (nonatomic, strong) NSButton *homepageEnabledButton;
@property (nonatomic, strong) NSButton *homepagePostsEnabledButton;
@property (nonatomic, strong) NSPopUpButton *homepagePostsPositionPopup;
@property (nonatomic, strong) NSTextField *homepagePostsLimitField;
@property (nonatomic, strong) NSTextField *homepagePostsHeadingField;
@property (nonatomic, strong) NSButton *sidebarEnabledButton;
@property (nonatomic, strong) NSButton *sidebarSocialEnabledButton;
@property (nonatomic, strong) NSButton *sidebarCategoriesEnabledButton;
@property (nonatomic, strong) NSButton *sidebarTagsEnabledButton;
@property (nonatomic, strong) NSButton *sidebarArchiveEnabledButton;
@property (nonatomic, strong) NSButton *sidebarCustomEnabledButton;
@property (nonatomic, strong) NSTextField *sidebarSocialTitleField;
@property (nonatomic, strong) NSTextField *sidebarCategoriesTitleField;
@property (nonatomic, strong) NSTextField *sidebarTagsTitleField;
@property (nonatomic, strong) NSTextField *sidebarArchiveTitleField;
@property (nonatomic, strong) NSTextField *sidebarCustomTitleField;
@property (nonatomic, strong) NSTextView *sidebarCustomBodyView;
@property (nonatomic, strong) NSScrollView *sidebarCustomBodyScroll;

@property (nonatomic, strong) NSTextField *titleField;
@property (nonatomic, strong) NSTextField *slugField;
@property (nonatomic, strong) NSPopUpButton *typePopup;
@property (nonatomic, strong) NSPopUpButton *statusPopup;
@property (nonatomic, strong) NSTextField *categoryField;
@property (nonatomic, strong) NSTextField *tagsField;
@property (nonatomic, strong) NSTextField *summaryField;
@property (nonatomic, strong) NSTextField *authorField;
@property (nonatomic, strong) NSTextField *coverField;
@property (nonatomic, strong) NSButton *allowCommentsButton;
@property (nonatomic, strong) NSButton *spellCheckButton;
@property (nonatomic, strong) NSButton *autoCorrectButton;
@property (nonatomic, strong) NSTextView *markdownView;
@property (nonatomic, strong) NSScrollView *editorScroll;
@property (nonatomic, strong) NSView *mediaPreviewContainer;
@property (nonatomic, strong) NSTextField *mediaPreviewLabel;
@property (nonatomic, strong) NSTextField *mediaDetailLabel;
@property (nonatomic, strong) NSImageView *mediaImageView;
@property (nonatomic, strong) AVPlayerView *mediaPlayerView;
@property (nonatomic, strong) NSButton *openMediaButton;
@property (nonatomic, strong) NSButton *mediaURLCopyButton;
@property (nonatomic, strong) NSButton *mediaEmbedCopyButton;
@property (nonatomic, copy) NSString *mediaPreviewURLString;
@property (nonatomic, strong) NSPopUpButton *commentStatusPopup;
@property (nonatomic, strong) NSButton *previousPageButton;
@property (nonatomic, strong) NSButton *nextPageButton;
@property (nonatomic, strong) NSTextField *pageInfoLabel;
@property (nonatomic, strong) NSPopUpButton *perPagePopup;
@end

@implementation TCMSAppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    self.section = @"posts";
    self.tableItems = [NSMutableArray array];
    self.allTableItems = [NSMutableArray array];
    NSInteger savedPerPage = [NSUserDefaults.standardUserDefaults integerForKey:@"contentListPerPage"];
    self.contentListPerPage = savedPerPage > 0 ? savedPerPage : 25;
    self.contentListPage = 1;
    self.editorItem = [self blankItemOfType:@"post"];
    self.editorMarkdown = @"# Untitled\n\nStart writing here.";
    self.originalSlug = @"";
    self.connectedCMSVersion = @"Unknown";
    self.activeHomepageSlug = @"default";
    self.client = [TCMSAPIClient new];
    [self loadSettings];
    [self buildMenus];
    [self buildWindow];
    [self showContentSection:@"posts"];
    [self refreshConnectedVersion];
    [self startAutosaveTimer];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self refreshWindowLayout];
    });
}

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)sender {
    return NO;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    if (!flag) {
        [self.window makeKeyAndOrderFront:nil];
    }
    return YES;
}

- (void)windowDidResize:(NSNotification *)notification {
    [self refreshWindowLayout];
}

- (void)refreshWindowLayout {
    [self.workspace layoutSubtreeIfNeeded];
    [self resizeEditorTextView];
    [self.tableView sizeLastColumnToFit];
}

- (void)resizeEditorTextView {
    if (!self.editorScroll || !self.markdownView) {
        return;
    }

    NSSize contentSize = self.editorScroll.contentSize;
    NSRect frame = self.markdownView.frame;
    frame.size.width = contentSize.width;
    frame.size.height = MAX(contentSize.height, frame.size.height);
    self.markdownView.frame = frame;
    self.markdownView.minSize = NSMakeSize(0, contentSize.height);
    self.markdownView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    self.markdownView.textContainer.containerSize = NSMakeSize(contentSize.width, CGFLOAT_MAX);
    self.markdownView.textContainer.widthTracksTextView = YES;
}

- (NSMutableDictionary *)blankItemOfType:(NSString *)type {
    NSString *title = [type isEqualToString:@"home"] ? @"New Homepage" : ([type isEqualToString:@"page"] ? @"New Page" : @"New Post");
    return [@{
        @"title": title,
        @"slug": @"",
        @"type": type,
        @"status": @"draft",
        @"date": [[NSDate date] description],
        @"category": [type isEqualToString:@"home"] ? @"Home" : @"Notes",
        @"tags": @[],
        @"summary": @"",
        @"author": @"Editor",
        @"cover": @"",
        @"allow_comments": @(![type isEqualToString:@"home"]),
        @"menu_order": @0
    } mutableCopy];
}

- (void)buildWindow {
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1180, 740)
                                             styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
    self.window.title = @"TCMS";
    self.window.minSize = NSMakeSize(1040, 680);
    self.window.delegate = self;
    self.window.releasedWhenClosed = NO;
    TCMSSetAccessibility(self.window.contentView, @"TCMS workspace", @"Manage posts, pages, media, comments, and settings.");
    [self.window center];

    NSView *content = self.window.contentView;
    NSView *sidebar = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 190, 740)];
    sidebar.autoresizingMask = NSViewHeightSizable | NSViewMaxXMargin;
    sidebar.wantsLayer = YES;
    sidebar.layer.backgroundColor = [NSColor colorWithCalibratedWhite:0.08 alpha:1].CGColor;
    TCMSSetAccessibility(sidebar, @"Navigation and status", @"Choose a TCMS section and hear current status messages.");
    [content addSubview:sidebar];

    NSTextField *brand = [self label:@"TCMS" frame:NSMakeRect(18, 680, 154, 34) font:[NSFont boldSystemFontOfSize:28]];
    brand.textColor = NSColor.whiteColor;
    TCMSSetAccessibility(brand, @"TCMS", @"Ty Clifford's Content Management System.");
    [sidebar addSubview:brand];

    self.versionStatusLabel = [self label:@"" frame:NSMakeRect(18, 622, 154, 48) font:[NSFont systemFontOfSize:11]];
    self.versionStatusLabel.textColor = [NSColor colorWithCalibratedWhite:0.72 alpha:1];
    self.versionStatusLabel.lineBreakMode = NSLineBreakByWordWrapping;
    TCMSSetAccessibility(self.versionStatusLabel, @"Version status", @"Mac client and connected TCMS versions.");
    [sidebar addSubview:self.versionStatusLabel];
    [self updateVersionStatusLabel];

    NSArray *buttons = @[
        @[@"Posts", @"posts"],
        @[@"Pages", @"pages"],
        @[@"Home", @"home"],
        @[@"Sidebar", @"sidebar"],
        @[@"Media", @"media"],
        @[@"Comments", @"comments"],
        @[@"Settings", @"settings"]
    ];
    CGFloat y = 568;
    for (NSArray *entry in buttons) {
        NSButton *button = [NSButton buttonWithTitle:entry[0] target:self action:@selector(sidebarClicked:)];
        button.identifier = entry[1];
        button.frame = NSMakeRect(18, y, 154, 36);
        button.bezelStyle = NSBezelStyleTexturedRounded;
        button.autoresizingMask = NSViewMinYMargin;
        TCMSSetAccessibility(button, [NSString stringWithFormat:@"Show %@", entry[0]], [NSString stringWithFormat:@"Switch to the %@ section.", entry[0]]);
        [sidebar addSubview:button];
        y -= 46;
    }

    self.statusLabel = [self label:@"Ready" frame:NSMakeRect(14, 14, 160, 80) font:[NSFont systemFontOfSize:12]];
    self.statusLabel.textColor = [NSColor colorWithCalibratedWhite:0.78 alpha:1];
    self.statusLabel.lineBreakMode = NSLineBreakByWordWrapping;
    self.statusLabel.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.statusLabel, @"Status", @"Latest TCMS status message.");
    TCMSSetAccessibilityValue(self.statusLabel, @"Ready");
    [sidebar addSubview:self.statusLabel];

    self.workspace = [[NSView alloc] initWithFrame:NSMakeRect(190, 0, 990, 740)];
    self.workspace.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    TCMSSetAccessibility(self.workspace, @"Posts section", @"Main TCMS editing workspace.");
    [content addSubview:self.workspace];
    [self.window makeKeyAndOrderFront:nil];
}

- (void)buildMenus {
    NSMenu *mainMenu = [NSMenu new];

    NSMenuItem *appItem = [NSMenuItem new];
    [mainMenu addItem:appItem];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"TCMS"];
    [appMenu addItemWithTitle:@"About TCMS" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *settings = [appMenu addItemWithTitle:@"Settings..." action:@selector(showSettingsFromMenu:) keyEquivalent:@","];
    settings.target = self;
    [appMenu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *servicesItem = [[NSMenuItem alloc] initWithTitle:@"Services" action:nil keyEquivalent:@""];
    NSMenu *servicesMenu = [[NSMenu alloc] initWithTitle:@"Services"];
    servicesItem.submenu = servicesMenu;
    [appMenu addItem:servicesItem];
    NSApp.servicesMenu = servicesMenu;
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Hide TCMS" action:@selector(hide:) keyEquivalent:@"h"];
    NSMenuItem *hideOthers = [appMenu addItemWithTitle:@"Hide Others" action:@selector(hideOtherApplications:) keyEquivalent:@"h"];
    hideOthers.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    [appMenu addItemWithTitle:@"Show All" action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Quit TCMS" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;

    NSMenuItem *fileItem = [NSMenuItem new];
    [mainMenu addItem:fileItem];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    NSMenuItem *newPost = [fileMenu addItemWithTitle:@"New Post" action:@selector(newContentFromMenu:) keyEquivalent:@"n"];
    newPost.target = self;
    NSMenuItem *update = [fileMenu addItemWithTitle:@"Update" action:@selector(updateContent) keyEquivalent:@"s"];
    update.target = self;
    NSMenuItem *saveDraft = [fileMenu addItemWithTitle:@"Save Draft" action:@selector(saveDraft) keyEquivalent:@"s"];
    saveDraft.target = self;
    saveDraft.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    NSMenuItem *publish = [fileMenu addItemWithTitle:@"Publish" action:@selector(publishContent) keyEquivalent:@""];
    publish.target = self;
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItemWithTitle:@"Close Window" action:@selector(performClose:) keyEquivalent:@"w"];
    fileItem.submenu = fileMenu;

    NSMenuItem *editItem = [NSMenuItem new];
    [mainMenu addItem:editItem];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    NSMenuItem *undo = [editMenu addItemWithTitle:@"Undo" action:@selector(undo:) keyEquivalent:@"z"];
    undo.target = self;
    NSMenuItem *redo = [editMenu addItemWithTitle:@"Redo" action:@selector(redo:) keyEquivalent:@"z"];
    redo.target = self;
    redo.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagShift;
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;

    NSMenuItem *windowItem = [NSMenuItem new];
    [mainMenu addItem:windowItem];
    NSMenu *windowMenu = [[NSMenu alloc] initWithTitle:@"Window"];
    [windowMenu addItemWithTitle:@"Minimize" action:@selector(performMiniaturize:) keyEquivalent:@"m"];
    [windowMenu addItemWithTitle:@"Zoom" action:@selector(performZoom:) keyEquivalent:@""];
    [windowMenu addItem:[NSMenuItem separatorItem]];
    [windowMenu addItemWithTitle:@"Bring All to Front" action:@selector(arrangeInFront:) keyEquivalent:@""];
    windowItem.submenu = windowMenu;
    NSApp.windowsMenu = windowMenu;

    NSApp.mainMenu = mainMenu;
}

- (NSTextField *)label:(NSString *)text frame:(NSRect)frame font:(NSFont *)font {
    NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
    label.stringValue = text;
    label.font = font;
    label.editable = NO;
    label.selectable = NO;
    label.bezeled = NO;
    label.drawsBackground = NO;
    label.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(label, text, nil);
    return label;
}

- (NSTextField *)field:(NSString *)placeholder frame:(NSRect)frame {
    NSTextField *field = [[NSTextField alloc] initWithFrame:frame];
    field.placeholderString = placeholder;
    field.delegate = self;
    field.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(field, placeholder, nil);
    return field;
}

- (void)sidebarClicked:(NSButton *)sender {
    NSString *target = sender.identifier;
    if ([target isEqualToString:@"posts"] || [target isEqualToString:@"pages"]) {
        [self showContentSection:target];
    } else if ([target isEqualToString:@"home"]) {
        [self showContentSection:@"home"];
    } else if ([target isEqualToString:@"sidebar"]) {
        [self showSidebarSection];
    } else if ([target isEqualToString:@"media"]) {
        [self showMediaSection];
    } else if ([target isEqualToString:@"comments"]) {
        [self showCommentsSection];
    } else {
        [self showSettingsSection];
    }
}

- (void)updateVersionStatusLabel {
    NSString *cmsVersion = self.connectedCMSVersion.length > 0 ? self.connectedCMSVersion : @"Unknown";
    self.versionStatusLabel.stringValue = [NSString stringWithFormat:@"Mac %@\nTCMS %@", TCMSMacClientVersion, cmsVersion];
    TCMSSetAccessibilityValue(self.versionStatusLabel, self.versionStatusLabel.stringValue);
}

- (void)refreshConnectedVersion {
    [self.client requestAction:@"ping" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            self.connectedCMSVersion = @"Unknown";
            [self updateVersionStatusLabel];
            return;
        }
        NSString *version = TCMSString(json[@"cms_version"]);
        if (version.length == 0) {
            version = TCMSString(json[@"version"]);
        }
        self.connectedCMSVersion = version.length > 0 ? version : @"Unknown";
        [self updateVersionStatusLabel];
    }];
}

- (void)clearWorkspace {
    for (NSView *view in self.workspace.subviews.copy) {
        [view removeFromSuperview];
    }
    self.editorScroll = nil;
    self.markdownView = nil;
    [self.mediaPlayerView.player pause];
    self.mediaPreviewContainer = nil;
    self.mediaPreviewLabel = nil;
    self.mediaDetailLabel = nil;
    self.mediaImageView = nil;
    self.mediaPlayerView = nil;
    self.openMediaButton = nil;
    self.mediaURLCopyButton = nil;
    self.mediaEmbedCopyButton = nil;
    self.mediaPreviewURLString = nil;
    self.homepageEnabledButton = nil;
    self.homepagePostsEnabledButton = nil;
    self.homepagePostsPositionPopup = nil;
    self.homepagePostsLimitField = nil;
    self.homepagePostsHeadingField = nil;
    self.siteSettingsScrollView = nil;
    self.siteSettingsDocumentView = nil;
    self.siteRawTextView = nil;
    self.siteSettingControls = nil;
    self.siteSettingTypes = nil;
    self.siteSettingTabStops = nil;
    self.siteSocialKeyPopup = nil;
    self.siteSocialKeyField = nil;
    self.siteSocialLabelField = nil;
    self.siteSocialURLField = nil;
    self.siteSocialAddButton = nil;
    self.siteSocialRemoveButton = nil;
    self.sidebarEnabledButton = nil;
    self.sidebarSocialEnabledButton = nil;
    self.sidebarCategoriesEnabledButton = nil;
    self.sidebarTagsEnabledButton = nil;
    self.sidebarArchiveEnabledButton = nil;
    self.sidebarCustomEnabledButton = nil;
    self.sidebarSocialTitleField = nil;
    self.sidebarCategoriesTitleField = nil;
    self.sidebarTagsTitleField = nil;
    self.sidebarArchiveTitleField = nil;
    self.sidebarCustomTitleField = nil;
    self.sidebarCustomBodyView = nil;
    self.sidebarCustomBodyScroll = nil;
}

- (void)announceAccessibilityMessage:(NSString *)message {
    if (message.length == 0) {
        return;
    }

    NSDictionary *info = @{
        NSAccessibilityAnnouncementKey: message,
        NSAccessibilityPriorityKey: @(NSAccessibilityPriorityMedium)
    };
    NSAccessibilityPostNotificationWithUserInfo(self.window ?: NSApp, NSAccessibilityAnnouncementRequestedNotification, info);
}

- (void)configureWorkspaceAccessibilityWithTitle:(NSString *)title heading:(NSView *)heading {
    NSString *label = [NSString stringWithFormat:@"%@ section", title.length > 0 ? title : @"TCMS"];
    TCMSSetAccessibility(self.workspace, label, @"Main TCMS workspace.");
    NSAccessibilityPostNotification(heading ?: self.workspace, NSAccessibilityLayoutChangedNotification);
}

- (void)showContentSection:(NSString *)section {
    self.section = section;
    [self clearWorkspace];
    BOOL isHome = [section isEqualToString:@"home"];
    NSString *type = isHome ? @"home" : ([section isEqualToString:@"pages"] ? @"page" : @"post");
    NSString *sectionTitle = isHome ? @"Homepages" : [section capitalizedString];
    self.contentListPage = 1;

    NSTextField *heading = [self label:sectionTitle frame:NSMakeRect(20, 690, 180, 28) font:[NSFont boldSystemFontOfSize:24]];
    [self.workspace addSubview:heading];
    [self configureWorkspaceAccessibilityWithTitle:sectionTitle heading:heading];
    NSButton *refreshButton = [self addButton:@"Refresh" frame:NSMakeRect(210, 690, 78, 30) action:@selector(refreshCurrentSection)];
    NSButton *newButton = [self addButton:@"New" frame:NSMakeRect(296, 690, 58, 30) action:@selector(newContent)];
    NSButton *draftButton = [self addButton:@"Draft" frame:NSMakeRect(362, 690, 70, 30) action:@selector(saveDraft)];
    NSButton *updateButton = [self addButton:@"Update" frame:NSMakeRect(440, 690, 76, 30) action:@selector(updateContent)];
    NSButton *publishButton = [self addButton:@"Publish" frame:NSMakeRect(524, 690, 78, 30) action:@selector(publishContent)];
    NSButton *activateButton = nil;
    CGFloat uploadX = 610;
    if (isHome) {
        activateButton = [self addButton:@"Make Active" frame:NSMakeRect(610, 690, 104, 30) action:@selector(makeActiveHomepage)];
        uploadX = 722;
    }
    NSButton *uploadMediaButton = [self addButton:@"Upload Media" frame:NSMakeRect(uploadX, 690, 118, 30) action:@selector(uploadEditorMedia)];
    NSButton *deleteButton = [self addButton:@"Delete" frame:NSMakeRect(uploadX + 126, 690, 70, 30) action:@selector(deleteContent)];
    TCMSSetAccessibility(refreshButton, [NSString stringWithFormat:@"Refresh %@ list", section], nil);
    TCMSSetAccessibility(newButton, [NSString stringWithFormat:@"Create new %@", type], nil);
    TCMSSetAccessibility(draftButton, @"Save current content as draft", nil);
    TCMSSetAccessibility(updateButton, @"Update current content", nil);
    TCMSSetAccessibility(publishButton, @"Publish current content", nil);
    if (activateButton) {
        TCMSSetAccessibility(activateButton, @"Make selected homepage active", @"Switch the public homepage to the selected homepage slug.");
    }
    TCMSSetAccessibility(uploadMediaButton, @"Upload media and insert it in the editor", nil);
    TCMSSetAccessibility(deleteButton, @"Delete current content", @"Deletes the selected post, page, or homepage after confirmation.");

    NSScrollView *listScroll = [self buildTableWithFrame:NSMakeRect(20, 56, 280, 614) columns:isHome ? @[@"title", @"status", @"active_marker"] : @[@"title", @"status"]];
    listScroll.autoresizingMask = NSViewHeightSizable | NSViewMaxXMargin;
    TCMSSetAccessibility(listScroll, [NSString stringWithFormat:@"%@ list", sectionTitle], @"Select a row to load it into the editor.");
    TCMSSetAccessibility(self.tableView, [NSString stringWithFormat:@"%@ table", sectionTitle], @"Select a row to load it into the editor.");
    [self configureContentContextMenu];
    self.previousPageButton = [NSButton buttonWithTitle:@"Previous" target:self action:@selector(previousContentPage)];
    self.previousPageButton.frame = NSMakeRect(20, 20, 78, 28);
    self.previousPageButton.bezelStyle = NSBezelStyleRounded;
    self.previousPageButton.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.previousPageButton, @"Previous page", [NSString stringWithFormat:@"Show the previous page of %@.", section]);
    [self.workspace addSubview:self.previousPageButton];

    self.pageInfoLabel = [self label:@"1 / 1" frame:NSMakeRect(104, 24, 66, 20) font:[NSFont systemFontOfSize:12]];
    self.pageInfoLabel.alignment = NSTextAlignmentCenter;
    self.pageInfoLabel.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.pageInfoLabel, @"Page", @"Current list page.");
    TCMSSetAccessibilityValue(self.pageInfoLabel, @"Page 1 of 1");
    [self.workspace addSubview:self.pageInfoLabel];

    self.nextPageButton = [NSButton buttonWithTitle:@"Next" target:self action:@selector(nextContentPage)];
    self.nextPageButton.frame = NSMakeRect(176, 20, 54, 28);
    self.nextPageButton.bezelStyle = NSBezelStyleRounded;
    self.nextPageButton.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.nextPageButton, @"Next page", [NSString stringWithFormat:@"Show the next page of %@.", section]);
    [self.workspace addSubview:self.nextPageButton];

    self.perPagePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(236, 20, 64, 28)];
    self.perPagePopup.autoresizingMask = NSViewMaxYMargin;
    self.perPagePopup.toolTip = @"Items per page";
    TCMSSetAccessibility(self.perPagePopup, @"Items per page", [NSString stringWithFormat:@"Choose how many %@ to show per page.", section]);
    self.perPagePopup.target = self;
    self.perPagePopup.action = @selector(contentPerPageChanged:);
    [self.perPagePopup addItemsWithTitles:@[@"10", @"25", @"50", @"100"]];
    NSString *perPageTitle = [NSString stringWithFormat:@"%ld", (long)self.contentListPerPage];
    if ([self.perPagePopup itemWithTitle:perPageTitle]) {
        [self.perPagePopup selectItemWithTitle:perPageTitle];
    } else {
        self.contentListPerPage = 25;
        [self.perPagePopup selectItemWithTitle:@"25"];
    }
    [self.workspace addSubview:self.perPagePopup];

    CGFloat left = 320;
    CGFloat width = self.workspace.bounds.size.width - left - 20;
    if (isHome) {
        [self.workspace addSubview:[self label:@"Homepage Settings" frame:NSMakeRect(left, 650, 138, 22) font:[NSFont systemFontOfSize:13]]];
        self.homepageEnabledButton = [NSButton checkboxWithTitle:@"Enabled" target:self action:@selector(saveHomepageSettings)];
        self.homepageEnabledButton.frame = NSMakeRect(left + 145, 648, 92, 24);
        self.homepagePostsEnabledButton = [NSButton checkboxWithTitle:@"Show posts" target:self action:@selector(saveHomepageSettings)];
        self.homepagePostsEnabledButton.frame = NSMakeRect(left + 242, 648, 104, 24);
        self.homepagePostsPositionPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(left + 352, 646, 88, 28)];
        [self.homepagePostsPositionPopup addItemsWithTitles:@[@"below", @"above"]];
        self.homepagePostsPositionPopup.target = self;
        self.homepagePostsPositionPopup.action = @selector(saveHomepageSettings);
        self.homepagePostsLimitField = [self field:@"Post limit" frame:NSMakeRect(left + 448, 646, 82, 28)];
        self.homepagePostsHeadingField = [self field:@"Posts heading" frame:NSMakeRect(left + 160, 612, width - 180, 28)];
        NSButton *saveHomeSettingsButton = [self addButton:@"Save Home Settings" frame:NSMakeRect(left, 612, 150, 30) action:@selector(saveHomepageSettings)];
        for (NSView *view in @[self.homepageEnabledButton, self.homepagePostsEnabledButton, self.homepagePostsPositionPopup, self.homepagePostsLimitField, self.homepagePostsHeadingField]) {
            view.autoresizingMask = NSViewMinYMargin;
            [self.workspace addSubview:view];
        }
        self.homepagePostsHeadingField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
        TCMSSetAccessibility(self.homepageEnabledButton, @"Enable homepage feature", nil);
        TCMSSetAccessibility(self.homepagePostsEnabledButton, @"Show latest posts on homepage", nil);
        TCMSSetAccessibility(self.homepagePostsPositionPopup, @"Homepage posts position", @"Choose whether posts appear above or below homepage content.");
        TCMSSetAccessibility(self.homepagePostsLimitField, @"Homepage post limit", nil);
        TCMSSetAccessibility(self.homepagePostsHeadingField, @"Homepage posts heading", nil);
        TCMSSetAccessibility(saveHomeSettingsButton, @"Save homepage settings", nil);
    }

    CGFloat titleY = isHome ? 574 : 646;
    CGFloat rowStep = 38;
    self.titleField = [self field:@"Title" frame:NSMakeRect(left, titleY, width - 230, 28)];
    self.titleField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.statusPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(left + width - 220, titleY, 100, 28)];
    self.statusPopup.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    TCMSSetAccessibility(self.statusPopup, @"Status", @"Choose draft or published.");
    [self.statusPopup addItemsWithTitles:@[@"draft", @"published"]];
    self.typePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(left + width - 110, titleY, 90, 28)];
    self.typePopup.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    TCMSSetAccessibility(self.typePopup, @"Content type", @"Choose post or page.");
    [self.typePopup addItemsWithTitles:isHome ? @[@"home"] : @[@"post", @"page"]];
    self.typePopup.enabled = !isHome;
    [self.workspace addSubview:self.titleField];
    [self.workspace addSubview:self.statusPopup];
    [self.workspace addSubview:self.typePopup];

    self.slugField = [self field:@"Slug" frame:NSMakeRect(left, titleY - rowStep, (width / 2) - 6, 28)];
    self.slugField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.categoryField = [self field:@"Category" frame:NSMakeRect(left + (width / 2) + 6, titleY - rowStep, (width / 2) - 26, 28)];
    self.categoryField.autoresizingMask = NSViewMinXMargin | NSViewWidthSizable | NSViewMinYMargin;
    self.tagsField = [self field:@"Tags" frame:NSMakeRect(left, titleY - (rowStep * 2), width - 20, 28)];
    self.tagsField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.summaryField = [self field:@"Summary" frame:NSMakeRect(left, titleY - (rowStep * 3), width - 20, 28)];
    self.summaryField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.authorField = [self field:@"Author" frame:NSMakeRect(left, titleY - (rowStep * 4), (width / 2) - 6, 28)];
    self.authorField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.coverField = [self field:@"Cover" frame:NSMakeRect(left + (width / 2) + 6, titleY - (rowStep * 4), (width / 2) - 26, 28)];
    self.coverField.autoresizingMask = NSViewMinXMargin | NSViewWidthSizable | NSViewMinYMargin;
    self.allowCommentsButton = [NSButton checkboxWithTitle:@"Allow comments" target:self action:@selector(markDirty)];
    self.allowCommentsButton.frame = NSMakeRect(left, titleY - (rowStep * 5) + 4, 180, 24);
    self.allowCommentsButton.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.allowCommentsButton, @"Allow comments", @"Allow readers to leave comments on this content.");
    self.spellCheckButton = [NSButton checkboxWithTitle:@"Spell check" target:self action:@selector(editorOptionChanged:)];
    self.spellCheckButton.frame = NSMakeRect(left + 190, titleY - (rowStep * 5) + 4, 120, 24);
    self.spellCheckButton.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.spellCheckButton, @"Spell check", @"Toggle continuous spell checking in the Markdown editor.");
    self.autoCorrectButton = [NSButton checkboxWithTitle:@"Auto-correct" target:self action:@selector(editorOptionChanged:)];
    self.autoCorrectButton.frame = NSMakeRect(left + 320, titleY - (rowStep * 5) + 4, 130, 24);
    self.autoCorrectButton.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.autoCorrectButton, @"Auto-correct", @"Toggle automatic corrections in the Markdown editor.");
    if (isHome) {
        self.allowCommentsButton.title = @"Homepages do not use comments";
        self.allowCommentsButton.enabled = NO;
        self.allowCommentsButton.state = NSControlStateValueOff;
    }
    for (NSView *view in @[self.slugField, self.categoryField, self.tagsField, self.summaryField, self.authorField, self.coverField, self.allowCommentsButton, self.spellCheckButton, self.autoCorrectButton]) {
        [self.workspace addSubview:view];
    }

    CGFloat editorTop = titleY - (rowStep * 5) - 8;
    self.editorScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(left, 20, width - 20, editorTop - 20)];
    self.editorScroll.borderType = NSBezelBorder;
    self.editorScroll.hasVerticalScroller = YES;
    self.editorScroll.hasHorizontalScroller = NO;
    self.editorScroll.autohidesScrollers = YES;
    self.editorScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    TCMSSetAccessibility(self.editorScroll, @"Markdown editor", @"Edit the Markdown body for the current post or page.");
    self.markdownView = [[TCMSMarkdownTextView alloc] initWithFrame:self.editorScroll.contentView.bounds];
    self.markdownView.font = [NSFont fontWithName:@"Menlo" size:13] ?: [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    self.markdownView.allowsUndo = YES;
    self.markdownView.verticallyResizable = YES;
    self.markdownView.horizontallyResizable = NO;
    self.markdownView.autoresizingMask = NSViewWidthSizable;
    self.markdownView.textContainer.widthTracksTextView = YES;
    self.markdownView.textContainer.heightTracksTextView = NO;
    self.markdownView.textContainerInset = NSMakeSize(8, 8);
    self.markdownView.delegate = self;
    TCMSSetAccessibility(self.markdownView, @"Markdown editor", @"Edit the Markdown body for the current post or page.");
    self.editorScroll.documentView = self.markdownView;
    [self.workspace addSubview:self.editorScroll];
    [self resizeEditorTextView];
    [self applyEditorTextOptions];

    self.editorItem = [self blankItemOfType:type];
    self.editorMarkdown = [NSString stringWithFormat:@"# %@\n\nStart writing here.", TCMSString(self.editorItem[@"title"])];
    self.originalSlug = @"";
    [self loadEditorFields];
    [self wireEditorKeyLoop];
    if (isHome) {
        [self refreshHomepageSettings];
        [self refreshHomeContent];
    } else {
        [self refreshContentType:type];
    }
    [self refreshWindowLayout];
}

- (void)showMediaSection {
    self.section = @"media";
    [self clearWorkspace];
    self.contentListPage = 1;
    NSTextField *heading = [self label:@"Media" frame:NSMakeRect(20, 690, 180, 28) font:[NSFont boldSystemFontOfSize:24]];
    [self.workspace addSubview:heading];
    [self configureWorkspaceAccessibilityWithTitle:@"Media" heading:heading];
    NSButton *refreshButton = [self addButton:@"Refresh" frame:NSMakeRect(210, 690, 78, 30) action:@selector(refreshCurrentSection)];
    NSButton *uploadButton = [self addButton:@"Upload" frame:NSMakeRect(296, 690, 78, 30) action:@selector(uploadMedia)];
    self.openMediaButton = [self addButton:@"Open" frame:NSMakeRect(382, 690, 66, 30) action:@selector(openSelectedMedia:)];
    self.openMediaButton.enabled = NO;
    self.mediaURLCopyButton = [self addButton:@"Copy URL" frame:NSMakeRect(456, 690, 88, 30) action:@selector(copySelectedMediaURL:)];
    self.mediaURLCopyButton.enabled = NO;
    self.mediaEmbedCopyButton = [self addButton:@"Copy Embed" frame:NSMakeRect(552, 690, 104, 30) action:@selector(copySelectedMediaEmbed:)];
    self.mediaEmbedCopyButton.enabled = NO;
    TCMSSetAccessibility(refreshButton, @"Refresh media list", nil);
    TCMSSetAccessibility(uploadButton, @"Upload media", @"Upload a file to the TCMS media library.");
    TCMSSetAccessibility(self.openMediaButton, @"Open selected media", @"Open the selected media item in the default app.");
    TCMSSetAccessibility(self.mediaURLCopyButton, @"Copy selected media URL", nil);
    TCMSSetAccessibility(self.mediaEmbedCopyButton, @"Copy Markdown embed for selected media", nil);

    NSScrollView *mediaScroll = [self buildTableWithFrame:NSMakeRect(20, 56, 420, 614) columns:@[@"name", @"mime", @"size"]];
    mediaScroll.autoresizingMask = NSViewHeightSizable | NSViewMaxXMargin;
    TCMSSetAccessibility(mediaScroll, @"Media list", @"Select a row to preview media.");
    TCMSSetAccessibility(self.tableView, @"Media table", @"Select a row to preview media.");
    self.tableView.target = self;
    self.tableView.doubleAction = @selector(openSelectedMedia:);
    [self configureMediaContextMenu];

    self.previousPageButton = [NSButton buttonWithTitle:@"Previous" target:self action:@selector(previousContentPage)];
    self.previousPageButton.frame = NSMakeRect(20, 20, 78, 28);
    self.previousPageButton.bezelStyle = NSBezelStyleRounded;
    self.previousPageButton.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.previousPageButton, @"Previous media page", nil);
    [self.workspace addSubview:self.previousPageButton];

    self.pageInfoLabel = [self label:@"1 / 1" frame:NSMakeRect(104, 24, 66, 20) font:[NSFont systemFontOfSize:12]];
    self.pageInfoLabel.alignment = NSTextAlignmentCenter;
    self.pageInfoLabel.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.pageInfoLabel, @"Page", @"Current media list page.");
    TCMSSetAccessibilityValue(self.pageInfoLabel, @"Page 1 of 1");
    [self.workspace addSubview:self.pageInfoLabel];

    self.nextPageButton = [NSButton buttonWithTitle:@"Next" target:self action:@selector(nextContentPage)];
    self.nextPageButton.frame = NSMakeRect(176, 20, 54, 28);
    self.nextPageButton.bezelStyle = NSBezelStyleRounded;
    self.nextPageButton.autoresizingMask = NSViewMaxYMargin;
    TCMSSetAccessibility(self.nextPageButton, @"Next media page", nil);
    [self.workspace addSubview:self.nextPageButton];

    self.perPagePopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(236, 20, 64, 28)];
    self.perPagePopup.autoresizingMask = NSViewMaxYMargin;
    self.perPagePopup.toolTip = @"Items per page";
    TCMSSetAccessibility(self.perPagePopup, @"Media items per page", nil);
    self.perPagePopup.target = self;
    self.perPagePopup.action = @selector(contentPerPageChanged:);
    [self.perPagePopup addItemsWithTitles:@[@"10", @"25", @"50", @"100"]];
    NSString *perPageTitle = [NSString stringWithFormat:@"%ld", (long)self.contentListPerPage];
    if ([self.perPagePopup itemWithTitle:perPageTitle]) {
        [self.perPagePopup selectItemWithTitle:perPageTitle];
    } else {
        self.contentListPerPage = 25;
        [self.perPagePopup selectItemWithTitle:@"25"];
    }
    [self.workspace addSubview:self.perPagePopup];

    CGFloat previewLeft = 460;
    CGFloat previewWidth = self.workspace.bounds.size.width - previewLeft - 20;
    self.mediaPreviewContainer = [[NSView alloc] initWithFrame:NSMakeRect(previewLeft, 20, previewWidth, 650)];
    self.mediaPreviewContainer.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.mediaPreviewContainer.wantsLayer = YES;
    self.mediaPreviewContainer.layer.backgroundColor = [NSColor colorWithCalibratedWhite:0.11 alpha:1].CGColor;
    TCMSSetAccessibility(self.mediaPreviewContainer, @"Media preview", @"Preview for the selected media item.");
    [self.workspace addSubview:self.mediaPreviewContainer];

    self.mediaPreviewLabel = [self label:@"No media selected" frame:NSMakeRect(16, 612, previewWidth - 32, 24) font:[NSFont boldSystemFontOfSize:15]];
    self.mediaPreviewLabel.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.mediaPreviewLabel.textColor = [NSColor colorWithCalibratedWhite:0.92 alpha:1];
    TCMSSetAccessibility(self.mediaPreviewLabel, @"Selected media", nil);
    TCMSSetAccessibilityValue(self.mediaPreviewLabel, @"No media selected");
    [self.mediaPreviewContainer addSubview:self.mediaPreviewLabel];

    self.mediaDetailLabel = [self label:@"" frame:NSMakeRect(16, 584, previewWidth - 32, 20) font:[NSFont systemFontOfSize:12]];
    self.mediaDetailLabel.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.mediaDetailLabel.textColor = [NSColor colorWithCalibratedWhite:0.72 alpha:1];
    TCMSSetAccessibility(self.mediaDetailLabel, @"Media details", nil);
    [self.mediaPreviewContainer addSubview:self.mediaDetailLabel];

    NSRect previewFrame = NSMakeRect(16, 16, previewWidth - 32, 552);
    self.mediaImageView = [[NSImageView alloc] initWithFrame:previewFrame];
    self.mediaImageView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.mediaImageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    self.mediaImageView.hidden = YES;
    TCMSSetAccessibility(self.mediaImageView, @"Image preview", @"Preview image for the selected media item.");
    [self.mediaPreviewContainer addSubview:self.mediaImageView];

    self.mediaPlayerView = [[AVPlayerView alloc] initWithFrame:previewFrame];
    self.mediaPlayerView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.mediaPlayerView.controlsStyle = AVPlayerViewControlsStyleDefault;
    self.mediaPlayerView.hidden = YES;
    TCMSSetAccessibility(self.mediaPlayerView, @"Media player", @"Play the selected audio or video item.");
    [self.mediaPreviewContainer addSubview:self.mediaPlayerView];

    [self resetMediaPreview];
    [self refreshMedia];
    [self refreshWindowLayout];
}

- (void)showCommentsSection {
    self.section = @"comments";
    [self clearWorkspace];
    NSTextField *heading = [self label:@"Comments" frame:NSMakeRect(20, 690, 180, 28) font:[NSFont boldSystemFontOfSize:24]];
    [self.workspace addSubview:heading];
    [self configureWorkspaceAccessibilityWithTitle:@"Comments" heading:heading];
    self.commentStatusPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(210, 690, 120, 30)];
    self.commentStatusPopup.autoresizingMask = NSViewMinYMargin;
    [self.commentStatusPopup addItemsWithTitles:@[@"pending", @"approved", @"spam", @"all"]];
    TCMSSetAccessibility(self.commentStatusPopup, @"Comment status filter", @"Choose which comments to list.");
    [self.workspace addSubview:self.commentStatusPopup];
    NSButton *refreshButton = [self addButton:@"Refresh" frame:NSMakeRect(340, 690, 90, 30) action:@selector(refreshCurrentSection)];
    NSButton *approveButton = [self addButton:@"Approve" frame:NSMakeRect(440, 690, 90, 30) action:@selector(approveComment)];
    NSButton *pendingButton = [self addButton:@"Pending" frame:NSMakeRect(540, 690, 90, 30) action:@selector(pendingComment)];
    NSButton *spamButton = [self addButton:@"Spam" frame:NSMakeRect(640, 690, 80, 30) action:@selector(spamComment)];
    NSButton *deleteButton = [self addButton:@"Delete" frame:NSMakeRect(730, 690, 80, 30) action:@selector(deleteComment)];
    TCMSSetAccessibility(refreshButton, @"Refresh comments", nil);
    TCMSSetAccessibility(approveButton, @"Approve selected comment", nil);
    TCMSSetAccessibility(pendingButton, @"Mark selected comment pending", nil);
    TCMSSetAccessibility(spamButton, @"Mark selected comment as spam", nil);
    TCMSSetAccessibility(deleteButton, @"Delete selected comment", @"Deletes the selected comment from the server.");
    NSScrollView *commentsScroll = [self buildTableWithFrame:NSMakeRect(20, 20, self.workspace.bounds.size.width - 40, 650) columns:@[@"author", @"status", @"slug", @"body"]];
    commentsScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    TCMSSetAccessibility(commentsScroll, @"Comments list", @"Select a comment row before moderating it.");
    TCMSSetAccessibility(self.tableView, @"Comments table", @"Select a comment row before moderating it.");
    [self refreshComments];
    [self refreshWindowLayout];
}

- (void)showSidebarSection {
    self.section = @"sidebar";
    [self clearWorkspace];
    NSTextField *heading = [self label:@"Sidebar" frame:NSMakeRect(20, 690, 180, 28) font:[NSFont boldSystemFontOfSize:24]];
    [self.workspace addSubview:heading];
    [self configureWorkspaceAccessibilityWithTitle:@"Sidebar" heading:heading];
    NSButton *refreshButton = [self addButton:@"Refresh" frame:NSMakeRect(210, 690, 78, 30) action:@selector(refreshSidebarSettings)];
    NSButton *saveButton = [self addButton:@"Save" frame:NSMakeRect(296, 690, 70, 30) action:@selector(saveSidebarSettings)];
    TCMSSetAccessibility(refreshButton, @"Refresh sidebar settings", nil);
    TCMSSetAccessibility(saveButton, @"Save sidebar settings", nil);

    self.sidebarEnabledButton = [NSButton checkboxWithTitle:@"Show site sidebar" target:nil action:nil];
    self.sidebarEnabledButton.frame = NSMakeRect(20, 646, 180, 24);
    self.sidebarEnabledButton.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.sidebarEnabledButton, @"Show site sidebar", @"Toggle the public site sidebar.");
    [self.workspace addSubview:self.sidebarEnabledButton];

    NSArray *rows = @[
        @[@"Social", @"sidebarSocialEnabledButton", @"sidebarSocialTitleField"],
        @[@"Categories", @"sidebarCategoriesEnabledButton", @"sidebarCategoriesTitleField"],
        @[@"Tags", @"sidebarTagsEnabledButton", @"sidebarTagsTitleField"],
        @[@"Archive", @"sidebarArchiveEnabledButton", @"sidebarArchiveTitleField"],
        @[@"Custom", @"sidebarCustomEnabledButton", @"sidebarCustomTitleField"]
    ];
    CGFloat y = 602;
    for (NSArray *row in rows) {
        NSString *label = row[0];
        [self.workspace addSubview:[self label:label frame:NSMakeRect(20, y + 2, 110, 22) font:[NSFont systemFontOfSize:13]]];
        NSButton *enabled = [NSButton checkboxWithTitle:@"Display" target:nil action:nil];
        enabled.frame = NSMakeRect(140, y, 96, 24);
        enabled.autoresizingMask = NSViewMinYMargin;
        NSTextField *titleField = [self field:[label stringByAppendingString:@" title"] frame:NSMakeRect(250, y - 2, 360, 28)];
        titleField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
        TCMSSetAccessibility(enabled, [NSString stringWithFormat:@"Display %@ sidebar section", label], nil);
        TCMSSetAccessibility(titleField, [NSString stringWithFormat:@"%@ sidebar title", label], nil);
        [self.workspace addSubview:enabled];
        [self.workspace addSubview:titleField];
        [self setValue:enabled forKey:row[1]];
        [self setValue:titleField forKey:row[2]];
        y -= 42;
    }

    [self.workspace addSubview:[self label:@"Custom Body" frame:NSMakeRect(20, 382, 160, 22) font:[NSFont systemFontOfSize:13]]];
    self.sidebarCustomBodyScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(20, 20, self.workspace.bounds.size.width - 40, 354)];
    self.sidebarCustomBodyScroll.borderType = NSBezelBorder;
    self.sidebarCustomBodyScroll.hasVerticalScroller = YES;
    self.sidebarCustomBodyScroll.hasHorizontalScroller = NO;
    self.sidebarCustomBodyScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    TCMSSetAccessibility(self.sidebarCustomBodyScroll, @"Custom sidebar body", @"Trusted Markdown, HTML, JavaScript, shortcodes, or PHP for the custom sidebar area.");
    self.sidebarCustomBodyView = [[TCMSMarkdownTextView alloc] initWithFrame:self.sidebarCustomBodyScroll.contentView.bounds];
    self.sidebarCustomBodyView.font = [NSFont fontWithName:@"Menlo" size:13] ?: [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    self.sidebarCustomBodyView.allowsUndo = YES;
    self.sidebarCustomBodyView.verticallyResizable = YES;
    self.sidebarCustomBodyView.horizontallyResizable = NO;
    self.sidebarCustomBodyView.autoresizingMask = NSViewWidthSizable;
    self.sidebarCustomBodyView.textContainer.widthTracksTextView = YES;
    self.sidebarCustomBodyView.textContainerInset = NSMakeSize(8, 8);
    TCMSSetAccessibility(self.sidebarCustomBodyView, @"Custom sidebar body", @"Edit trusted sidebar Markdown and HTML.");
    self.sidebarCustomBodyScroll.documentView = self.sidebarCustomBodyView;
    [self.workspace addSubview:self.sidebarCustomBodyScroll];

    [self wireSidebarKeyLoop];
    [self refreshSidebarSettings];
    [self refreshWindowLayout];
}

- (void)wireSidebarKeyLoop {
    self.sidebarEnabledButton.nextKeyView = self.sidebarSocialEnabledButton;
    self.sidebarSocialEnabledButton.nextKeyView = self.sidebarSocialTitleField;
    self.sidebarSocialTitleField.nextKeyView = self.sidebarCategoriesEnabledButton;
    self.sidebarCategoriesEnabledButton.nextKeyView = self.sidebarCategoriesTitleField;
    self.sidebarCategoriesTitleField.nextKeyView = self.sidebarTagsEnabledButton;
    self.sidebarTagsEnabledButton.nextKeyView = self.sidebarTagsTitleField;
    self.sidebarTagsTitleField.nextKeyView = self.sidebarArchiveEnabledButton;
    self.sidebarArchiveEnabledButton.nextKeyView = self.sidebarArchiveTitleField;
    self.sidebarArchiveTitleField.nextKeyView = self.sidebarCustomEnabledButton;
    self.sidebarCustomEnabledButton.nextKeyView = self.sidebarCustomTitleField;
    self.sidebarCustomTitleField.nextKeyView = self.sidebarCustomBodyView;
    self.sidebarCustomBodyView.nextKeyView = self.sidebarEnabledButton;
    self.window.initialFirstResponder = self.sidebarEnabledButton;
}

- (NSDictionary *)sidebarSection:(NSDictionary *)sections key:(NSString *)key defaultTitle:(NSString *)title {
    NSDictionary *section = [sections[key] isKindOfClass:[NSDictionary class]] ? sections[key] : @{};
    NSMutableDictionary *normalized = [NSMutableDictionary dictionary];
    normalized[@"enabled"] = @([section[@"enabled"] boolValue]);
    NSString *sectionTitle = TCMSString(section[@"title"]);
    normalized[@"title"] = sectionTitle.length > 0 ? sectionTitle : title;
    normalized[@"body"] = TCMSString(section[@"body"]);
    return normalized;
}

- (void)refreshSidebarSettings {
    [self syncClientFromSettingsFields];
    [self.client requestAction:@"sidebar.get" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        [self applySidebarSettings:settings];
        [self setStatus:@"Sidebar settings loaded."];
    }];
}

- (void)applySidebarSettings:(NSDictionary *)settings {
    if (![settings isKindOfClass:[NSDictionary class]]) {
        return;
    }
    NSDictionary *sections = [settings[@"sections"] isKindOfClass:[NSDictionary class]] ? settings[@"sections"] : @{};
    NSDictionary *social = [self sidebarSection:sections key:@"social" defaultTitle:@"Social"];
    NSDictionary *categories = [self sidebarSection:sections key:@"categories" defaultTitle:@"Categories"];
    NSDictionary *tags = [self sidebarSection:sections key:@"tags" defaultTitle:@"Tags"];
    NSDictionary *archive = [self sidebarSection:sections key:@"archive" defaultTitle:@"Archive"];
    NSDictionary *custom = [self sidebarSection:sections key:@"custom" defaultTitle:@"Sidebar"];

    self.sidebarEnabledButton.state = [settings[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarSocialEnabledButton.state = [social[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarCategoriesEnabledButton.state = [categories[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarTagsEnabledButton.state = [tags[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarArchiveEnabledButton.state = [archive[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarCustomEnabledButton.state = [custom[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.sidebarSocialTitleField.stringValue = TCMSString(social[@"title"]);
    self.sidebarCategoriesTitleField.stringValue = TCMSString(categories[@"title"]);
    self.sidebarTagsTitleField.stringValue = TCMSString(tags[@"title"]);
    self.sidebarArchiveTitleField.stringValue = TCMSString(archive[@"title"]);
    self.sidebarCustomTitleField.stringValue = TCMSString(custom[@"title"]);
    self.sidebarCustomBodyView.string = TCMSString(custom[@"body"]);
}

- (NSDictionary *)sidebarSettingsPayload {
    return @{
        @"enabled": @(self.sidebarEnabledButton.state == NSControlStateValueOn),
        @"sections": @{
            @"social": @{
                @"enabled": @(self.sidebarSocialEnabledButton.state == NSControlStateValueOn),
                @"title": self.sidebarSocialTitleField.stringValue ?: @"Social"
            },
            @"categories": @{
                @"enabled": @(self.sidebarCategoriesEnabledButton.state == NSControlStateValueOn),
                @"title": self.sidebarCategoriesTitleField.stringValue ?: @"Categories"
            },
            @"tags": @{
                @"enabled": @(self.sidebarTagsEnabledButton.state == NSControlStateValueOn),
                @"title": self.sidebarTagsTitleField.stringValue ?: @"Tags"
            },
            @"archive": @{
                @"enabled": @(self.sidebarArchiveEnabledButton.state == NSControlStateValueOn),
                @"title": self.sidebarArchiveTitleField.stringValue ?: @"Archive"
            },
            @"custom": @{
                @"enabled": @(self.sidebarCustomEnabledButton.state == NSControlStateValueOn),
                @"title": self.sidebarCustomTitleField.stringValue ?: @"Sidebar",
                @"body": self.sidebarCustomBodyView.textStorage.string ?: self.sidebarCustomBodyView.string ?: @""
            }
        }
    };
}

- (void)saveSidebarSettings {
    [self commitCurrentEditing];
    [self syncClientFromSettingsFields];
    NSDictionary *body = @{@"settings": [self sidebarSettingsPayload]};
    [self.client requestAction:@"sidebar.save" query:@{} method:@"POST" body:body completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        [self applySidebarSettings:settings];
        [self setStatus:@"Sidebar settings saved."];
    }];
}

- (void)showSettingsSection {
    self.section = @"settings";
    [self clearWorkspace];
    NSTextField *heading = [self label:@"Settings" frame:NSMakeRect(20, 690, 220, 28) font:[NSFont boldSystemFontOfSize:24]];
    [self.workspace addSubview:heading];
    [self configureWorkspaceAccessibilityWithTitle:@"Settings" heading:heading];

    [self.workspace addSubview:[self label:@"Mac Connection" frame:NSMakeRect(20, 650, 180, 24) font:[NSFont boldSystemFontOfSize:15]]];
    [self.workspace addSubview:[self label:@"TCMS URL" frame:NSMakeRect(20, 610, 140, 24) font:[NSFont systemFontOfSize:13]]];
    [self.workspace addSubview:[self label:@"Username" frame:NSMakeRect(20, 566, 140, 24) font:[NSFont systemFontOfSize:13]]];
    [self.workspace addSubview:[self label:@"Password" frame:NSMakeRect(20, 522, 140, 24) font:[NSFont systemFontOfSize:13]]];
    [self.workspace addSubview:[self label:@"Draft View Key" frame:NSMakeRect(20, 478, 140, 24) font:[NSFont systemFontOfSize:13]]];
    [self.workspace addSubview:[self label:@"Autosave Seconds" frame:NSMakeRect(20, 434, 140, 24) font:[NSFont systemFontOfSize:13]]];
    [self.workspace addSubview:[self label:@"Version" frame:NSMakeRect(20, 350, 140, 24) font:[NSFont systemFontOfSize:13]]];

    self.siteField = [self field:@"https://example.com/blog" frame:NSMakeRect(170, 608, 250, 28)];
    self.siteField.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.siteField, @"TCMS URL", @"Base URL for the TCMS site.");
    self.usernameField = [self field:@"admin" frame:NSMakeRect(170, 564, 250, 28)];
    self.usernameField.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.usernameField, @"Username", @"Username for the TCMS API.");
    self.passwordField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(170, 520, 250, 28)];
    self.passwordField.delegate = self;
    self.passwordField.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.passwordField, @"Password", @"Password for the TCMS API.");
    self.draftViewKeyField = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(170, 476, 250, 28)];
    self.draftViewKeyField.placeholderString = @"Optional draft view key";
    self.draftViewKeyField.delegate = self;
    self.draftViewKeyField.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.draftViewKeyField, @"Draft view key", @"Key appended to draft preview URLs when copying or opening draft content.");
    self.autosaveField = [self field:@"30" frame:NSMakeRect(170, 432, 120, 28)];
    TCMSSetAccessibility(self.autosaveField, @"Autosave seconds", @"Minimum autosave interval is 10 seconds.");
    self.autosaveField.autoresizingMask = NSViewMinYMargin;
    self.remoteAutosaveButton = [NSButton checkboxWithTitle:@"Also save remotely as draft" target:nil action:nil];
    self.remoteAutosaveButton.frame = NSMakeRect(170, 390, 260, 24);
    self.remoteAutosaveButton.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.remoteAutosaveButton, @"Also save remotely as draft", @"When enabled, autosave sends a draft copy to the server.");
    for (NSView *view in @[self.siteField, self.usernameField, self.passwordField, self.draftViewKeyField, self.autosaveField, self.remoteAutosaveButton]) {
        [self.workspace addSubview:view];
    }
    NSTextField *versionLabel = [self label:TCMSMacClientVersion frame:NSMakeRect(170, 350, 260, 24) font:[NSFont systemFontOfSize:13]];
    versionLabel.textColor = [NSColor colorWithCalibratedWhite:0.72 alpha:1];
    TCMSSetAccessibility(versionLabel, @"Mac client version", nil);
    TCMSSetAccessibilityValue(versionLabel, TCMSMacClientVersion);
    [self.workspace addSubview:versionLabel];

    NSButton *saveButton = [self addButton:@"Save Settings" frame:NSMakeRect(170, 298, 120, 32) action:@selector(saveSettings)];
    NSButton *testButton = [self addButton:@"Test Auth" frame:NSMakeRect(300, 298, 100, 32) action:@selector(testConnection)];
    TCMSSetAccessibility(saveButton, @"Save settings", nil);
    TCMSSetAccessibility(testButton, @"Test authentication", @"Save settings, then test the TCMS API credentials.");

    CGFloat siteLeft = 450;
    CGFloat siteWidth = self.workspace.bounds.size.width - siteLeft - 20;
    NSTextField *siteHeading = [self label:@"Site JSON" frame:NSMakeRect(siteLeft, 690, 140, 28) font:[NSFont boldSystemFontOfSize:20]];
    [self.workspace addSubview:siteHeading];
    NSButton *loadSiteButton = [self addButton:@"Load Site" frame:NSMakeRect(siteLeft + 140, 690, 92, 30) action:@selector(loadSiteSettings)];
    NSButton *saveSiteFieldsButton = [self addButton:@"Save Fields" frame:NSMakeRect(siteLeft + 240, 690, 104, 30) action:@selector(saveSiteSettingsFromFields)];
    NSButton *saveRawButton = [self addButton:@"Save Raw" frame:NSMakeRect(siteLeft + 352, 690, 92, 30) action:@selector(saveRawSiteSettings)];
    TCMSSetAccessibility(loadSiteButton, @"Load site JSON settings", nil);
    TCMSSetAccessibility(saveSiteFieldsButton, @"Save structured site setting fields", nil);
    TCMSSetAccessibility(saveRawButton, @"Save raw site JSON", nil);

    [self.workspace addSubview:[self label:@"Fields" frame:NSMakeRect(siteLeft, 656, 100, 22) font:[NSFont systemFontOfSize:13]]];
    self.siteSettingsScrollView = [[NSScrollView alloc] initWithFrame:NSMakeRect(siteLeft, 460, siteWidth, 190)];
    self.siteSettingsScrollView.borderType = NSBezelBorder;
    self.siteSettingsScrollView.hasVerticalScroller = YES;
    self.siteSettingsScrollView.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.siteSettingsDocumentView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, siteWidth - 18, 190)];
    self.siteSettingsScrollView.documentView = self.siteSettingsDocumentView;
    TCMSSetAccessibility(self.siteSettingsScrollView, @"Structured site settings", @"Edit individual site.json setting fields.");
    [self.workspace addSubview:self.siteSettingsScrollView];

    [self.workspace addSubview:[self label:@"Social Add/Remove" frame:NSMakeRect(siteLeft, 426, 180, 22) font:[NSFont systemFontOfSize:13]]];
    self.siteSocialKeyPopup = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(siteLeft, 396, 140, 28)];
    self.siteSocialKeyPopup.target = self;
    self.siteSocialKeyPopup.action = @selector(siteSocialSelectionChanged:);
    self.siteSocialKeyPopup.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(self.siteSocialKeyPopup, @"Existing social links", @"Choose a social link to edit or remove.");
    [self.workspace addSubview:self.siteSocialKeyPopup];
    self.siteSocialKeyField = [self field:@"Key" frame:NSMakeRect(siteLeft + 150, 396, 130, 28)];
    self.siteSocialLabelField = [self field:@"Label" frame:NSMakeRect(siteLeft + 290, 396, siteWidth - 290, 28)];
    self.siteSocialURLField = [self field:@"URL" frame:NSMakeRect(siteLeft, 358, siteWidth - 216, 28)];
    self.siteSocialAddButton = [self addButton:@"Add/Update" frame:NSMakeRect(siteLeft + siteWidth - 206, 358, 106, 30) action:@selector(addOrUpdateSiteSocial)];
    self.siteSocialRemoveButton = [self addButton:@"Remove" frame:NSMakeRect(siteLeft + siteWidth - 92, 358, 92, 30) action:@selector(removeSelectedSiteSocial)];
    self.siteSocialKeyField.autoresizingMask = NSViewMinYMargin;
    self.siteSocialLabelField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    self.siteSocialURLField.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    TCMSSetAccessibility(self.siteSocialKeyField, @"Social key", @"Any social network or link key, such as github, bluesky, newsletter, or custom.");
    TCMSSetAccessibility(self.siteSocialLabelField, @"Social label", nil);
    TCMSSetAccessibility(self.siteSocialURLField, @"Social URL", @"Any URL or path for the social link.");
    TCMSSetAccessibility(self.siteSocialAddButton, @"Add or update social link", nil);
    TCMSSetAccessibility(self.siteSocialRemoveButton, @"Remove selected social link", nil);
    [self.workspace addSubview:self.siteSocialKeyField];
    [self.workspace addSubview:self.siteSocialLabelField];
    [self.workspace addSubview:self.siteSocialURLField];

    [self.workspace addSubview:[self label:@"Raw JSON" frame:NSMakeRect(siteLeft, 326, 100, 22) font:[NSFont systemFontOfSize:13]]];
    NSScrollView *rawScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(siteLeft, 20, siteWidth, 300)];
    rawScroll.borderType = NSBezelBorder;
    rawScroll.hasVerticalScroller = YES;
    rawScroll.hasHorizontalScroller = NO;
    rawScroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.siteRawTextView = [[TCMSMarkdownTextView alloc] initWithFrame:rawScroll.contentView.bounds];
    self.siteRawTextView.font = [NSFont fontWithName:@"Menlo" size:12] ?: [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    self.siteRawTextView.allowsUndo = YES;
    self.siteRawTextView.verticallyResizable = YES;
    self.siteRawTextView.horizontallyResizable = NO;
    self.siteRawTextView.autoresizingMask = NSViewWidthSizable;
    self.siteRawTextView.textContainer.widthTracksTextView = YES;
    self.siteRawTextView.textContainerInset = NSMakeSize(8, 8);
    self.siteRawTextView.delegate = self;
    rawScroll.documentView = self.siteRawTextView;
    TCMSSetAccessibility(rawScroll, @"Raw site JSON", @"Edit the full site.json document directly.");
    TCMSSetAccessibility(self.siteRawTextView, @"Raw site JSON editor", nil);
    [self.workspace addSubview:rawScroll];

    [self populateSettingsFields];
    [self wireSettingsKeyLoop];
    [self loadSiteSettings];
    [self refreshWindowLayout];
}

- (NSButton *)addButton:(NSString *)title frame:(NSRect)frame action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action];
    button.frame = frame;
    button.bezelStyle = NSBezelStyleRounded;
    button.autoresizingMask = NSViewMinYMargin;
    TCMSSetAccessibility(button, title, nil);
    [self.workspace addSubview:button];
    return button;
}

- (NSScrollView *)buildTableWithFrame:(NSRect)frame columns:(NSArray<NSString *> *)columns {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    scroll.borderType = NSBezelBorder;
    scroll.hasVerticalScroller = YES;
    self.tableView = [[TCMSTableView alloc] initWithFrame:scroll.bounds];
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    self.tableView.columnAutoresizingStyle = NSTableViewUniformColumnAutoresizingStyle;
    TCMSSetAccessibility(scroll, @"Table", @"Use arrow keys to move through rows.");
    TCMSSetAccessibility(self.tableView, @"Table", @"Use arrow keys to move through rows.");
    for (NSString *identifier in columns) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:identifier];
        column.title = [identifier capitalizedString];
        column.width = frame.size.width / MAX(columns.count, 1);
        [self.tableView addTableColumn:column];
    }
    scroll.documentView = self.tableView;
    [self.workspace addSubview:scroll];
    return scroll;
}

- (NSInteger)contentListTotalPages {
    NSInteger perPage = MAX(1, self.contentListPerPage);
    NSInteger total = self.allTableItems.count;
    return MAX(1, (total + perPage - 1) / perPage);
}

- (void)applyContentListPagination {
    NSInteger total = self.allTableItems.count;
    NSInteger perPage = MAX(1, self.contentListPerPage);
    NSInteger totalPages = [self contentListTotalPages];
    self.contentListPage = MIN(MAX(1, self.contentListPage), totalPages);

    if (total == 0) {
        self.tableItems = [NSMutableArray array];
    } else {
        NSInteger start = MIN((self.contentListPage - 1) * perPage, total);
        NSInteger count = MIN(perPage, total - start);
        self.tableItems = [NSMutableArray arrayWithArray:[self.allTableItems subarrayWithRange:NSMakeRange((NSUInteger)start, (NSUInteger)count)]];
    }

    [self.tableView deselectAll:nil];
    [self.tableView reloadData];
    NSString *pageText = total == 0 ? @"0 / 0" : [NSString stringWithFormat:@"%ld / %ld", (long)self.contentListPage, (long)totalPages];
    self.pageInfoLabel.stringValue = pageText;
    TCMSSetAccessibilityValue(self.pageInfoLabel, total == 0 ? @"No pages" : [NSString stringWithFormat:@"Page %ld of %ld", (long)self.contentListPage, (long)totalPages]);
    self.previousPageButton.enabled = total > 0 && self.contentListPage > 1;
    self.nextPageButton.enabled = total > 0 && self.contentListPage < totalPages;
    self.perPagePopup.enabled = total > 0;
    if ([self.section isEqualToString:@"media"]) {
        [self resetMediaPreview];
    }
    TCMSSetAccessibilityValue(self.tableView, [self currentListStatusMessage]);
    [self refreshWindowLayout];
}

- (NSString *)contentListStatusMessageForType:(NSString *)type {
    NSInteger total = self.allTableItems.count;
    NSString *noun = [type isEqualToString:@"media"] ? @"media items" : ([type isEqualToString:@"home"] ? @"homepages" : ([type isEqualToString:@"page"] ? @"pages" : @"posts"));
    if (total == 0) {
        return [NSString stringWithFormat:@"No %@ found.", noun];
    }
    NSInteger perPage = MAX(1, self.contentListPerPage);
    NSInteger start = ((self.contentListPage - 1) * perPage) + 1;
    NSInteger end = start + self.tableItems.count - 1;
    return [NSString stringWithFormat:@"Showing %ld-%ld of %ld %@.", (long)start, (long)end, (long)total, noun];
}

- (NSString *)currentListStatusMessage {
    if ([self.section isEqualToString:@"media"]) {
        return [self contentListStatusMessageForType:@"media"];
    }
    if ([self.section isEqualToString:@"home"]) {
        return [self contentListStatusMessageForType:@"home"];
    }
    return [self contentListStatusMessageForType:[self.section isEqualToString:@"pages"] ? @"page" : @"post"];
}

- (void)previousContentPage {
    if (self.contentListPage <= 1) {
        return;
    }
    self.contentListPage -= 1;
    [self applyContentListPagination];
    [self setStatus:[self currentListStatusMessage]];
}

- (void)nextContentPage {
    NSInteger totalPages = [self contentListTotalPages];
    if (self.contentListPage >= totalPages) {
        return;
    }
    self.contentListPage += 1;
    [self applyContentListPagination];
    [self setStatus:[self currentListStatusMessage]];
}

- (void)contentPerPageChanged:(id)sender {
    NSInteger selected = MAX(1, self.perPagePopup.titleOfSelectedItem.integerValue);
    self.contentListPerPage = selected;
    self.contentListPage = 1;
    [NSUserDefaults.standardUserDefaults setInteger:selected forKey:@"contentListPerPage"];
    [self applyContentListPagination];
    [self setStatus:[self currentListStatusMessage]];
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView {
    return self.tableItems.count;
}

- (NSView *)tableView:(NSTableView *)tableView viewForTableColumn:(NSTableColumn *)tableColumn row:(NSInteger)row {
    NSTextField *field = [tableView makeViewWithIdentifier:tableColumn.identifier owner:self];
    if (!field) {
        field = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, tableColumn.width, 24)];
        field.identifier = tableColumn.identifier;
        field.editable = NO;
        field.selectable = NO;
        field.bezeled = NO;
        field.drawsBackground = NO;
        field.lineBreakMode = NSLineBreakByTruncatingTail;
    }
    NSDictionary *item = self.tableItems[row];
    field.stringValue = [tableColumn.identifier isEqualToString:@"size"] ? TCMSFormatBytes(item[@"size"]) : TCMSString(item[tableColumn.identifier]);
    TCMSSetAccessibility(field, [NSString stringWithFormat:@"%@: %@", tableColumn.title ?: TCMSString(tableColumn.identifier), field.stringValue], nil);
    return field;
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification {
    NSInteger row = self.tableView.selectedRow;
    if (row < 0 || row >= self.tableItems.count) {
        return;
    }
    NSDictionary *item = self.tableItems[row];
    if ([self.section isEqualToString:@"posts"] || [self.section isEqualToString:@"pages"]) {
        [self loadContentSlug:TCMSString(item[@"slug"])];
    } else if ([self.section isEqualToString:@"home"]) {
        [self loadHomeSlug:TCMSString(item[@"slug"])];
    } else if ([self.section isEqualToString:@"media"]) {
        [self previewMediaItem:item];
    }
}

- (void)loadSettings {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.client.baseURLString = [defaults stringForKey:@"baseURL"] ?: @"http://127.0.0.1:8097";
    self.client.username = [defaults stringForKey:@"username"] ?: @"admin";
    self.client.password = [defaults stringForKey:@"password"] ?: @"";
    self.client.draftViewKey = [defaults stringForKey:@"draftViewKey"] ?: @"";
}

- (void)populateSettingsFields {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.siteField.stringValue = self.client.baseURLString ?: @"";
    self.usernameField.stringValue = self.client.username ?: @"";
    self.passwordField.stringValue = self.client.password ?: @"";
    self.draftViewKeyField.stringValue = self.client.draftViewKey ?: @"";
    NSInteger interval = [defaults integerForKey:@"autosaveInterval"];
    self.autosaveField.stringValue = [NSString stringWithFormat:@"%ld", (long)(interval > 0 ? interval : 30)];
    self.remoteAutosaveButton.state = [defaults boolForKey:@"remoteAutosave"] ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)syncClientFromSettingsFields {
    if (self.siteField) {
        self.client.baseURLString = self.siteField.stringValue;
    }
    if (self.usernameField) {
        self.client.username = self.usernameField.stringValue;
    }
    if (self.passwordField) {
        self.client.password = self.passwordField.stringValue;
    }
    if (self.draftViewKeyField) {
        self.client.draftViewKey = self.draftViewKeyField.stringValue;
    }
}

- (void)commitCurrentEditing {
    NSResponder *responder = self.window.firstResponder;
    if ([responder isKindOfClass:[NSTextView class]]) {
        NSTextView *textView = (NSTextView *)responder;
        if (textView.hasMarkedText) {
            [textView unmarkText];
        }
    }
    [self.window makeFirstResponder:self.workspace ?: self.window.contentView];
}

- (void)saveSettings {
    [self commitCurrentEditing];
    [self syncClientFromSettingsFields];
    NSInteger interval = MAX(10, self.autosaveField.integerValue);
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:self.client.baseURLString forKey:@"baseURL"];
    [defaults setObject:self.client.username forKey:@"username"];
    [defaults setObject:self.client.password forKey:@"password"];
    [defaults setObject:self.client.draftViewKey forKey:@"draftViewKey"];
    [defaults setInteger:interval forKey:@"autosaveInterval"];
    [defaults setBool:self.remoteAutosaveButton.state == NSControlStateValueOn forKey:@"remoteAutosave"];
    [self startAutosaveTimer];
    [self setStatus:@"Settings saved."];
}

- (void)loadSiteSettings {
    [self commitCurrentEditing];
    [self syncClientFromSettingsFields];
    [self.client requestAction:@"site.get" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        self.siteSettingsDraft = TCMSDeepMutableCopy(settings);
        NSString *raw = TCMSString(json[@"raw"]);
        self.siteRawTextView.string = raw.length > 0 ? raw : TCMSJSONString(settings);
        [self rebuildSiteSettingsFieldsWithSettings:settings];
        [self refreshSiteSocialControlsSelectingKey:nil];
        [self setStatus:@"Site settings loaded."];
    }];
}

- (NSDictionary *)parsedRawSiteSettings {
    NSString *raw = self.siteRawTextView.textStorage.string ?: self.siteRawTextView.string ?: @"";
    NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return nil;
    }
    id decoded = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [decoded isKindOfClass:[NSDictionary class]] ? decoded : nil;
}

- (void)applyRawSiteSettingsToGUIIfValid {
    NSDictionary *settings = [self parsedRawSiteSettings];
    if (!settings) {
        return;
    }
    NSString *selectedKey = self.siteSocialKeyField.stringValue ?: @"";
    self.siteSettingsDraft = TCMSDeepMutableCopy(settings);
    [self rebuildSiteSettingsFieldsWithSettings:settings];
    [self refreshSiteSocialControlsSelectingKey:selectedKey];
}

- (NSArray<NSDictionary *> *)siteSettingRowsForObject:(id)object prefix:(NSString *)prefix {
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray array];
    if (![object isKindOfClass:[NSDictionary class]]) {
        return rows;
    }

    NSArray *keys = [[(NSDictionary *)object allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (id keyObject in keys) {
        NSString *key = TCMSString(keyObject);
        if (key.length == 0) {
            continue;
        }
        NSString *path = prefix.length > 0 ? [prefix stringByAppendingFormat:@".%@", key] : key;
        id value = [(NSDictionary *)object objectForKey:keyObject] ?: @"";
        if ([value isKindOfClass:[NSDictionary class]]) {
            [rows addObject:@{@"kind": @"section", @"path": path}];
            [rows addObjectsFromArray:[self siteSettingRowsForObject:value prefix:path]];
        } else {
            [rows addObject:@{@"kind": @"field", @"path": path, @"value": value}];
        }
    }
    return rows;
}

- (NSString *)stringForSiteSettingValue:(id)value {
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)value stringValue];
    }
    if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSDictionary class]]) {
        return TCMSJSONString(value);
    }
    return @"";
}

- (NSString *)siteSettingTypeForValue:(id)value {
    if ([value isKindOfClass:[NSNumber class]]) {
        NSNumber *number = value;
        if (TCMSNumberIsBool(number)) {
            return @"bool";
        }
        const char *type = number.objCType;
        if (strcmp(type, @encode(float)) == 0 || strcmp(type, @encode(double)) == 0) {
            return @"double";
        }
        return @"integer";
    }
    if ([value isKindOfClass:[NSArray class]]) {
        return @"array";
    }
    return @"string";
}

- (void)rebuildSiteSettingsFieldsWithSettings:(NSDictionary *)settings {
    if (!self.siteSettingsDocumentView || !self.siteSettingsScrollView) {
        return;
    }
    for (NSView *view in self.siteSettingsDocumentView.subviews.copy) {
        [view removeFromSuperview];
    }
    self.siteSettingControls = [NSMutableDictionary dictionary];
    self.siteSettingTypes = [NSMutableDictionary dictionary];
    NSMutableArray<NSView *> *tabStops = [NSMutableArray array];

    NSArray<NSDictionary *> *rows = [self siteSettingRowsForObject:settings prefix:@""];
    CGFloat rowHeight = 34;
    CGFloat width = MAX(self.siteSettingsScrollView.contentSize.width - 18, 420);
    CGFloat height = MAX(self.siteSettingsScrollView.contentSize.height, (rows.count * rowHeight) + 16);
    self.siteSettingsDocumentView.frame = NSMakeRect(0, 0, width, height);

    CGFloat y = height - 30;
    for (NSDictionary *row in rows) {
        NSString *kind = TCMSString(row[@"kind"]);
        NSString *path = TCMSString(row[@"path"]);
        if ([kind isEqualToString:@"section"]) {
            NSTextField *sectionLabel = [self label:path frame:NSMakeRect(8, y, width - 16, 22) font:[NSFont boldSystemFontOfSize:12]];
            sectionLabel.textColor = [NSColor colorWithCalibratedWhite:0.55 alpha:1];
            [self.siteSettingsDocumentView addSubview:sectionLabel];
        } else {
            id value = row[@"value"];
            NSString *type = [self siteSettingTypeForValue:value];
            NSTextField *label = [self label:path frame:NSMakeRect(8, y + 2, 190, 22) font:[NSFont systemFontOfSize:12]];
            label.lineBreakMode = NSLineBreakByTruncatingMiddle;
            [self.siteSettingsDocumentView addSubview:label];
            NSControl *control = nil;
            if ([type isEqualToString:@"bool"]) {
                NSButton *button = [NSButton checkboxWithTitle:@"" target:nil action:nil];
                button.frame = NSMakeRect(210, y, 28, 24);
                button.state = [value boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
                control = button;
            } else {
                NSTextField *field = [[NSTextField alloc] initWithFrame:NSMakeRect(210, y - 2, width - 224, 28)];
                field.stringValue = [self stringForSiteSettingValue:value];
                field.delegate = self;
                field.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
                control = field;
            }
            TCMSSetAccessibility(control, path, nil);
            [self.siteSettingsDocumentView addSubview:control];
            self.siteSettingControls[path] = control;
            self.siteSettingTypes[path] = type;
            [tabStops addObject:control];
        }
        y -= rowHeight;
    }
    self.siteSettingTabStops = tabStops;
    [self wireSettingsKeyLoop];
}

- (id)valueForSiteSettingControl:(NSControl *)control type:(NSString *)type path:(NSString *)path valid:(BOOL *)valid {
    if ([type isEqualToString:@"bool"]) {
        return @([(NSButton *)control state] == NSControlStateValueOn);
    }

    NSString *raw = [control isKindOfClass:[NSTextField class]] ? [(NSTextField *)control stringValue] : TCMSString(control.objectValue);
    if ([type isEqualToString:@"integer"]) {
        return @(raw.integerValue);
    }
    if ([type isEqualToString:@"double"]) {
        return @(raw.doubleValue);
    }
    if ([type isEqualToString:@"array"]) {
        NSData *data = [raw dataUsingEncoding:NSUTF8StringEncoding];
        NSError *error = nil;
        id decoded = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:&error] : nil;
        if (![decoded isKindOfClass:[NSArray class]]) {
            *valid = NO;
            [self setStatus:[NSString stringWithFormat:@"%@ must be a JSON array.", path]];
            return nil;
        }
        return decoded;
    }
    return raw ?: @"";
}

- (void)setSiteSettingsValue:(id)value forPath:(NSString *)path inSettings:(NSMutableDictionary *)settings {
    NSArray<NSString *> *parts = [path componentsSeparatedByString:@"."];
    if (parts.count == 0) {
        return;
    }

    NSMutableDictionary *cursor = settings;
    for (NSUInteger index = 0; index + 1 < parts.count; index++) {
        NSString *part = parts[index];
        id child = cursor[part];
        if (![child isKindOfClass:[NSMutableDictionary class]]) {
            child = [NSMutableDictionary dictionary];
            cursor[part] = child;
        }
        cursor = child;
    }
    cursor[parts.lastObject] = value ?: @"";
}

- (NSMutableDictionary *)currentMutableSiteSettingsDraft {
    if ([self.siteSettingsDraft isKindOfClass:[NSDictionary class]]) {
        return TCMSDeepMutableCopy(self.siteSettingsDraft);
    }
    return [NSMutableDictionary dictionary];
}

- (NSMutableDictionary *)mutableSocialSettingsInSettings:(NSMutableDictionary *)settings {
    id social = settings[@"social"];
    if ([social isKindOfClass:[NSDictionary class]]) {
        social = TCMSDeepMutableCopy(social);
    } else {
        social = [NSMutableDictionary dictionary];
    }
    settings[@"social"] = social;
    return social;
}

- (NSDictionary *)currentSocialSettings {
    id social = self.siteSettingsDraft[@"social"];
    return [social isKindOfClass:[NSDictionary class]] ? social : @{};
}

- (NSString *)selectedSiteSocialKey {
    NSString *key = [self.siteSocialKeyField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (key.length > 0) {
        return key;
    }
    NSString *selected = self.siteSocialKeyPopup.titleOfSelectedItem ?: @"";
    return [selected isEqualToString:@"Select social"] ? @"" : selected;
}

- (void)refreshSiteSocialControlsSelectingKey:(NSString *)selectedKey {
    if (!self.siteSocialKeyPopup) {
        return;
    }

    NSDictionary *social = [self currentSocialSettings];
    NSArray *keys = [[social allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [self.siteSocialKeyPopup removeAllItems];
    [self.siteSocialKeyPopup addItemWithTitle:@"Select social"];
    for (id keyObject in keys) {
        NSString *key = TCMSString(keyObject);
        if (key.length > 0) {
            [self.siteSocialKeyPopup addItemWithTitle:key];
        }
    }

    NSString *keyToSelect = TCMSString(selectedKey);
    if (keyToSelect.length > 0 && [self.siteSocialKeyPopup itemWithTitle:keyToSelect]) {
        [self.siteSocialKeyPopup selectItemWithTitle:keyToSelect];
        [self loadSiteSocialFieldsForKey:keyToSelect];
    } else {
        [self.siteSocialKeyPopup selectItemAtIndex:0];
        self.siteSocialKeyField.stringValue = @"";
        self.siteSocialLabelField.stringValue = @"";
        self.siteSocialURLField.stringValue = @"";
    }
}

- (void)loadSiteSocialFieldsForKey:(NSString *)key {
    NSDictionary *social = [self currentSocialSettings];
    id entry = social[key];
    NSDictionary *entryDict = [entry isKindOfClass:[NSDictionary class]] ? entry : @{};
    self.siteSocialKeyField.stringValue = key ?: @"";
    self.siteSocialLabelField.stringValue = TCMSString(entryDict[@"label"]);
    self.siteSocialURLField.stringValue = TCMSString(entryDict[@"url"]);
}

- (void)siteSocialSelectionChanged:(id)sender {
    NSString *selected = self.siteSocialKeyPopup.titleOfSelectedItem ?: @"";
    if ([selected isEqualToString:@"Select social"]) {
        self.siteSocialKeyField.stringValue = @"";
        self.siteSocialLabelField.stringValue = @"";
        self.siteSocialURLField.stringValue = @"";
        return;
    }
    [self loadSiteSocialFieldsForKey:selected];
}

- (void)applySiteSettingsDraftToRawAndFieldsSelectingSocialKey:(NSString *)selectedKey {
    NSDictionary *settings = [self.siteSettingsDraft isKindOfClass:[NSDictionary class]] ? self.siteSettingsDraft : @{};
    self.siteRawTextView.string = TCMSJSONString(settings);
    [self rebuildSiteSettingsFieldsWithSettings:settings];
    [self refreshSiteSocialControlsSelectingKey:selectedKey];
}

- (void)addOrUpdateSiteSocial {
    [self commitCurrentEditing];
    NSMutableDictionary *settings = [self currentMutableSiteSettingsDraft];
    NSMutableDictionary *social = [self mutableSocialSettingsInSettings:settings];
    NSString *key = [self.siteSocialKeyField.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (key.length == 0) {
        [self setStatus:@"Enter a social key before adding it."];
        return;
    }

    NSString *label = self.siteSocialLabelField.stringValue ?: @"";
    NSString *url = self.siteSocialURLField.stringValue ?: @"";
    social[key] = @{
        @"label": label.length > 0 ? label : key,
        @"url": url
    };
    self.siteSettingsDraft = settings;
    [self applySiteSettingsDraftToRawAndFieldsSelectingSocialKey:key];
    [self setStatus:[NSString stringWithFormat:@"Social link %@ updated. Save Fields to apply it remotely.", key]];
}

- (void)removeSelectedSiteSocial {
    [self commitCurrentEditing];
    NSMutableDictionary *settings = [self currentMutableSiteSettingsDraft];
    NSMutableDictionary *social = [self mutableSocialSettingsInSettings:settings];
    NSString *key = [self selectedSiteSocialKey];
    if (key.length == 0 || !social[key]) {
        [self setStatus:@"Choose a social link to remove."];
        return;
    }

    [social removeObjectForKey:key];
    self.siteSettingsDraft = settings;
    [self applySiteSettingsDraftToRawAndFieldsSelectingSocialKey:nil];
    [self setStatus:[NSString stringWithFormat:@"Social link %@ removed. Save Fields to apply it remotely.", key]];
}

- (void)saveSiteSettingsPayload:(NSDictionary *)payload statusMessage:(NSString *)message {
    [self syncClientFromSettingsFields];
    [self.client requestAction:@"site.save" query:@{} method:@"POST" body:payload completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        self.siteSettingsDraft = TCMSDeepMutableCopy(settings);
        NSString *raw = TCMSString(json[@"raw"]);
        self.siteRawTextView.string = raw.length > 0 ? raw : TCMSJSONString(settings);
        [self rebuildSiteSettingsFieldsWithSettings:settings];
        [self refreshSiteSocialControlsSelectingKey:nil];
        [self setStatus:message ?: @"Site settings saved."];
        [self refreshConnectedVersion];
    }];
}

- (void)saveSiteSettingsFromFields {
    [self commitCurrentEditing];
    NSMutableDictionary *settings = [self.siteSettingsDraft isKindOfClass:[NSDictionary class]]
        ? TCMSDeepMutableCopy(self.siteSettingsDraft)
        : [NSMutableDictionary dictionary];
    BOOL valid = YES;
    NSArray *paths = [[self.siteSettingControls allKeys] sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    for (NSString *path in paths) {
        NSControl *control = self.siteSettingControls[path];
        NSString *type = self.siteSettingTypes[path] ?: @"string";
        id value = [self valueForSiteSettingControl:control type:type path:path valid:&valid];
        if (!valid) {
            return;
        }
        [self setSiteSettingsValue:value forPath:path inSettings:settings];
    }
    [self saveSiteSettingsPayload:@{@"settings": settings} statusMessage:@"Site settings saved from fields."];
}

- (void)saveRawSiteSettings {
    [self commitCurrentEditing];
    NSString *raw = self.siteRawTextView.textStorage.string ?: self.siteRawTextView.string ?: @"";
    [self saveSiteSettingsPayload:@{@"raw": raw} statusMessage:@"Raw site JSON saved."];
}

- (BOOL)isContentSection {
    return [self.section isEqualToString:@"posts"] || [self.section isEqualToString:@"pages"] || [self.section isEqualToString:@"home"];
}

- (void)showSettingsFromMenu:(id)sender {
    [self showSettingsSection];
}

- (void)newContentFromMenu:(id)sender {
    if (![self isContentSection]) {
        [self showContentSection:@"posts"];
    }
    [self newContent];
}

- (NSUndoManager *)activeUndoManager {
    NSResponder *responder = self.window.firstResponder;
    NSUndoManager *manager = [responder respondsToSelector:@selector(undoManager)] ? [responder undoManager] : nil;
    return manager ?: self.window.undoManager;
}

- (void)undo:(id)sender {
    NSUndoManager *manager = [self activeUndoManager];
    if (manager.canUndo) {
        [manager undo];
    }
}

- (void)redo:(id)sender {
    NSUndoManager *manager = [self activeUndoManager];
    if (manager.canRedo) {
        [manager redo];
    }
}

- (BOOL)validateMenuItem:(NSMenuItem *)menuItem {
    SEL action = menuItem.action;
    if (action == @selector(undo:)) {
        return [self activeUndoManager].canUndo;
    }
    if (action == @selector(redo:)) {
        return [self activeUndoManager].canRedo;
    }
    if (action == @selector(updateContent) || action == @selector(saveDraft) || action == @selector(publishContent)) {
        return [self isContentSection] && self.markdownView != nil;
    }
    if (action == @selector(copySelectedContentURL:)) {
        return [self isContentSection] && [self selectedTableItem] != nil;
    }
    if (action == @selector(openSelectedContent:)) {
        return [self isContentSection] && [self selectedTableItem] != nil;
    }
    if (action == @selector(copySelectedMediaURL:) || action == @selector(copySelectedMediaEmbed:) || action == @selector(openSelectedMedia:)) {
        return [self.section isEqualToString:@"media"] && [self selectedTableItem] != nil;
    }
    return YES;
}

- (BOOL)spellCheckEnabled {
    if ([NSUserDefaults.standardUserDefaults objectForKey:@"editorSpellCheck"] == nil) {
        return YES;
    }
    return [NSUserDefaults.standardUserDefaults boolForKey:@"editorSpellCheck"];
}

- (BOOL)autoCorrectEnabled {
    return [NSUserDefaults.standardUserDefaults boolForKey:@"editorAutoCorrect"];
}

- (void)applyEditorTextOptions {
    BOOL spellCheck = [self spellCheckEnabled];
    BOOL autoCorrect = [self autoCorrectEnabled];
    self.markdownView.continuousSpellCheckingEnabled = spellCheck;
    self.markdownView.automaticSpellingCorrectionEnabled = autoCorrect;
    self.markdownView.automaticTextReplacementEnabled = autoCorrect;
    self.markdownView.automaticQuoteSubstitutionEnabled = autoCorrect;
    self.markdownView.automaticDashSubstitutionEnabled = autoCorrect;
    self.spellCheckButton.state = spellCheck ? NSControlStateValueOn : NSControlStateValueOff;
    self.autoCorrectButton.state = autoCorrect ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)editorOptionChanged:(id)sender {
    [NSUserDefaults.standardUserDefaults setBool:self.spellCheckButton.state == NSControlStateValueOn forKey:@"editorSpellCheck"];
    [NSUserDefaults.standardUserDefaults setBool:self.autoCorrectButton.state == NSControlStateValueOn forKey:@"editorAutoCorrect"];
    [self applyEditorTextOptions];
}

- (void)wireEditorKeyLoop {
    self.previousPageButton.nextKeyView = self.nextPageButton;
    self.nextPageButton.nextKeyView = self.perPagePopup;
    if ([self.section isEqualToString:@"home"] && self.homepageEnabledButton) {
        self.perPagePopup.nextKeyView = self.homepageEnabledButton;
        self.homepageEnabledButton.nextKeyView = self.homepagePostsEnabledButton;
        self.homepagePostsEnabledButton.nextKeyView = self.homepagePostsPositionPopup;
        self.homepagePostsPositionPopup.nextKeyView = self.homepagePostsLimitField;
        self.homepagePostsLimitField.nextKeyView = self.homepagePostsHeadingField;
        self.homepagePostsHeadingField.nextKeyView = self.titleField;
    } else {
        self.perPagePopup.nextKeyView = self.titleField;
    }
    self.titleField.nextKeyView = self.statusPopup;
    self.statusPopup.nextKeyView = self.typePopup;
    self.typePopup.nextKeyView = self.slugField;
    self.slugField.nextKeyView = self.categoryField;
    self.categoryField.nextKeyView = self.tagsField;
    self.tagsField.nextKeyView = self.summaryField;
    self.summaryField.nextKeyView = self.authorField;
    self.authorField.nextKeyView = self.coverField;
    self.coverField.nextKeyView = self.allowCommentsButton;
    self.allowCommentsButton.nextKeyView = self.spellCheckButton;
    self.spellCheckButton.nextKeyView = self.autoCorrectButton;
    self.autoCorrectButton.nextKeyView = self.markdownView;
    self.markdownView.nextKeyView = self.previousPageButton;
    self.window.initialFirstResponder = self.titleField;
}

- (void)wireSettingsKeyLoop {
    self.siteField.nextKeyView = self.usernameField;
    self.usernameField.nextKeyView = self.passwordField;
    self.passwordField.nextKeyView = self.draftViewKeyField;
    self.draftViewKeyField.nextKeyView = self.autosaveField;
    self.autosaveField.nextKeyView = self.remoteAutosaveButton;
    NSView *firstSocialControl = self.siteSocialKeyPopup ?: self.siteRawTextView;
    NSView *firstSiteSetting = self.siteSettingTabStops.firstObject ?: firstSocialControl;
    self.remoteAutosaveButton.nextKeyView = firstSiteSetting ?: self.siteField;
    for (NSUInteger index = 0; index < self.siteSettingTabStops.count; index++) {
        NSView *current = self.siteSettingTabStops[index];
        NSView *next = (index + 1 < self.siteSettingTabStops.count) ? self.siteSettingTabStops[index + 1] : firstSocialControl;
        current.nextKeyView = next ?: self.siteField;
    }
    self.siteSocialKeyPopup.nextKeyView = self.siteSocialKeyField;
    self.siteSocialKeyField.nextKeyView = self.siteSocialLabelField;
    self.siteSocialLabelField.nextKeyView = self.siteSocialURLField;
    self.siteSocialURLField.nextKeyView = self.siteSocialAddButton;
    self.siteSocialAddButton.nextKeyView = self.siteSocialRemoveButton;
    self.siteSocialRemoveButton.nextKeyView = self.siteRawTextView;
    self.siteRawTextView.nextKeyView = self.siteField;
    self.window.initialFirstResponder = self.siteField;
}

- (void)testConnection {
    [self saveSettings];
    [self.client requestAction:@"ping" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (!error) {
            NSString *version = TCMSString(json[@"cms_version"]);
            if (version.length == 0) {
                version = TCMSString(json[@"version"]);
            }
            self.connectedCMSVersion = version.length > 0 ? version : @"Unknown";
            [self updateVersionStatusLabel];
        }
        [self setStatus:error ? error.localizedDescription : [NSString stringWithFormat:@"Connected. Authenticated: %@", [json[@"authenticated"] boolValue] ? @"yes" : @"no"]];
    }];
}

- (void)refreshCurrentSection {
    if ([self.section isEqualToString:@"posts"]) {
        [self refreshContentType:@"post"];
    } else if ([self.section isEqualToString:@"pages"]) {
        [self refreshContentType:@"page"];
    } else if ([self.section isEqualToString:@"home"]) {
        [self refreshHomepageSettings];
        [self refreshHomeContent];
    } else if ([self.section isEqualToString:@"sidebar"]) {
        [self refreshSidebarSettings];
    } else if ([self.section isEqualToString:@"media"]) {
        [self refreshMedia];
    } else if ([self.section isEqualToString:@"comments"]) {
        [self refreshComments];
    }
}

- (void)refreshContentType:(NSString *)type {
    [self.client requestAction:@"content.list" query:@{@"type": type, @"include_drafts": @"1"} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSArray *items = [json[@"items"] isKindOfClass:[NSArray class]] ? json[@"items"] : @[];
        self.allTableItems = [NSMutableArray arrayWithArray:items];
        [self applyContentListPagination];
        [self setStatus:[self contentListStatusMessageForType:type]];
    }];
}

- (void)loadContentSlug:(NSString *)slug {
    if (slug.length == 0) {
        return;
    }
    [self.client requestAction:@"content.get" query:@{@"slug": slug} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        self.editorItem = [json[@"item"] mutableCopy];
        self.editorMarkdown = TCMSString(self.editorItem[@"markdown"]);
        self.originalSlug = TCMSString(self.editorItem[@"slug"]);
        self.dirty = NO;
        [self loadEditorFields];
        [self setStatus:[NSString stringWithFormat:@"Loaded %@.", TCMSString(self.editorItem[@"title"])]];
    }];
}

- (void)refreshHomeContent {
    [self.client requestAction:@"home.list" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        [self applyHomepageSettings:settings];
        NSArray *items = [json[@"items"] isKindOfClass:[NSArray class]] ? json[@"items"] : @[];
        self.allTableItems = [NSMutableArray arrayWithArray:items];
        [self applyContentListPagination];
        [self setStatus:[self contentListStatusMessageForType:@"home"]];
    }];
}

- (void)loadHomeSlug:(NSString *)slug {
    if (slug.length == 0) {
        return;
    }
    [self.client requestAction:@"home.get" query:@{@"slug": slug} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        self.editorItem = [json[@"item"] mutableCopy];
        self.editorMarkdown = TCMSString(self.editorItem[@"markdown"]);
        self.originalSlug = TCMSString(self.editorItem[@"slug"]);
        self.dirty = NO;
        [self loadEditorFields];
        [self setStatus:[NSString stringWithFormat:@"Loaded homepage %@.", TCMSString(self.editorItem[@"title"])]];
    }];
}

- (void)refreshHomepageSettings {
    [self.client requestAction:@"homepage.get" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        [self applyHomepageSettings:settings];
    }];
}

- (void)applyHomepageSettings:(NSDictionary *)settings {
    if (![settings isKindOfClass:[NSDictionary class]]) {
        return;
    }
    self.activeHomepageSlug = TCMSString(settings[@"slug"]).length ? TCMSString(settings[@"slug"]) : @"default";
    NSDictionary *posts = [settings[@"posts"] isKindOfClass:[NSDictionary class]] ? settings[@"posts"] : @{};
    self.homepageEnabledButton.state = [settings[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.homepagePostsEnabledButton.state = [posts[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    NSString *position = TCMSString(posts[@"position"]).length ? TCMSString(posts[@"position"]) : @"below";
    [self.homepagePostsPositionPopup selectItemWithTitle:position];
    self.homepagePostsLimitField.stringValue = TCMSString(posts[@"limit"]).length ? TCMSString(posts[@"limit"]) : @"0";
    self.homepagePostsHeadingField.stringValue = TCMSString(posts[@"heading"]);
}

- (NSDictionary *)homepageSettingsPayloadWithSlug:(NSString *)slug {
    NSString *activeSlug = slug.length > 0 ? slug : (self.activeHomepageSlug.length > 0 ? self.activeHomepageSlug : TCMSString(self.editorItem[@"slug"]));
    if (activeSlug.length == 0) {
        activeSlug = @"default";
    }
    return @{
        @"enabled": @(self.homepageEnabledButton.state == NSControlStateValueOn),
        @"slug": activeSlug,
        @"posts": @{
            @"enabled": @(self.homepagePostsEnabledButton.state == NSControlStateValueOn),
            @"position": self.homepagePostsPositionPopup.titleOfSelectedItem ?: @"below",
            @"limit": @(MAX(0, self.homepagePostsLimitField.integerValue)),
            @"heading": self.homepagePostsHeadingField.stringValue ?: @""
        }
    };
}

- (void)saveHomepageSettings {
    [self saveHomepageSettingsWithSlug:self.activeHomepageSlug.length > 0 ? self.activeHomepageSlug : nil refresh:YES];
}

- (void)saveHomepageSettingsWithSlug:(NSString *)slug refresh:(BOOL)refresh {
    NSDictionary *body = @{@"settings": [self homepageSettingsPayloadWithSlug:slug]};
    [self.client requestAction:@"homepage.save" query:@{} method:@"POST" body:body completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *settings = [json[@"settings"] isKindOfClass:[NSDictionary class]] ? json[@"settings"] : @{};
        [self applyHomepageSettings:settings];
        [self setStatus:@"Homepage settings saved."];
        if (refresh) {
            [self refreshHomeContent];
        }
    }];
}

- (void)makeActiveHomepage {
    NSString *slug = TCMSString(self.editorItem[@"slug"]);
    if (slug.length == 0) {
        [self setStatus:@"Save this homepage before making it active."];
        return;
    }
    self.homepageEnabledButton.state = NSControlStateValueOn;
    [self saveHomepageSettingsWithSlug:slug refresh:YES];
}

- (void)newContent {
    NSString *type = [self.section isEqualToString:@"home"] ? @"home" : ([self.section isEqualToString:@"pages"] ? @"page" : @"post");
    self.editorItem = [self blankItemOfType:type];
    self.editorMarkdown = [type isEqualToString:@"home"]
        ? @"<section>\n    <p>Start building this homepage here.</p>\n</section>"
        : [NSString stringWithFormat:@"# %@\n\nStart writing here.", TCMSString(self.editorItem[@"title"])];
    self.originalSlug = @"";
    [self loadEditorFields];
    [self markDirty];
}

- (void)loadEditorFields {
    self.titleField.stringValue = TCMSString(self.editorItem[@"title"]);
    self.slugField.stringValue = TCMSString(self.editorItem[@"slug"]);
    [self.statusPopup selectItemWithTitle:TCMSString(self.editorItem[@"status"]).length ? TCMSString(self.editorItem[@"status"]) : @"draft"];
    [self.typePopup selectItemWithTitle:TCMSString(self.editorItem[@"type"]).length ? TCMSString(self.editorItem[@"type"]) : @"post"];
    self.categoryField.stringValue = TCMSString(self.editorItem[@"category"]);
    self.tagsField.stringValue = TCMSJoinTags(self.editorItem[@"tags"]);
    self.summaryField.stringValue = TCMSString(self.editorItem[@"summary"]);
    self.authorField.stringValue = TCMSString(self.editorItem[@"author"]);
    self.coverField.stringValue = TCMSString(self.editorItem[@"cover"]);
    self.allowCommentsButton.state = [self.editorItem[@"allow_comments"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    self.markdownView.string = self.editorMarkdown ?: @"";
}

- (NSMutableDictionary *)editorPayloadItemWithStatus:(NSString *)status {
    NSMutableDictionary *item = [self.editorItem mutableCopy] ?: [NSMutableDictionary dictionary];
    BOOL isHome = [self.section isEqualToString:@"home"];
    item[@"title"] = self.titleField.stringValue;
    item[@"slug"] = self.slugField.stringValue;
    item[@"type"] = isHome ? @"home" : (self.typePopup.titleOfSelectedItem ?: @"post");
    item[@"status"] = status ?: (self.statusPopup.titleOfSelectedItem ?: @"draft");
    item[@"category"] = self.categoryField.stringValue;
    item[@"tags"] = TCMSTagsFromString(self.tagsField.stringValue);
    item[@"summary"] = self.summaryField.stringValue;
    item[@"author"] = self.authorField.stringValue;
    item[@"cover"] = self.coverField.stringValue;
    item[@"allow_comments"] = @(isHome ? NO : self.allowCommentsButton.state == NSControlStateValueOn);
    return item;
}

- (NSString *)contentKindForItem:(NSDictionary *)item capitalized:(BOOL)capitalized {
    NSString *type = [TCMSString(item[@"type"]) lowercaseString];
    NSString *kind = [type isEqualToString:@"home"] ? @"homepage" : ([type isEqualToString:@"page"] ? @"page" : @"post");
    return capitalized ? [kind capitalizedString] : kind;
}

- (NSString *)contentTitleForItem:(NSDictionary *)item {
    NSString *title = TCMSString(item[@"title"]);
    if (title.length == 0) {
        title = TCMSString(item[@"slug"]);
    }
    return title.length > 0 ? title : @"Untitled";
}

- (NSString *)confirmationMessageForItem:(NSDictionary *)item action:(NSString *)action {
    NSString *kind = [self contentKindForItem:item capitalized:YES];
    NSString *title = [self contentTitleForItem:item];
    return [NSString stringWithFormat:@"%@ \"%@\" was %@.", kind, title, action];
}

- (void)showConfirmationWithTitle:(NSString *)title message:(NSString *)message {
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleInformational;
    alert.messageText = title.length > 0 ? title : @"Done";
    alert.informativeText = message.length > 0 ? message : @"The action completed successfully.";
    [alert addButtonWithTitle:@"OK"];
    if (self.window) {
        [alert beginSheetModalForWindow:self.window completionHandler:nil];
    } else {
        [alert runModal];
    }
}

- (void)confirmDestructiveActionWithTitle:(NSString *)title message:(NSString *)message confirmButton:(NSString *)confirmButton completion:(void (^)(BOOL confirmed))completion {
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = NSAlertStyleWarning;
    alert.messageText = title.length > 0 ? title : @"Confirm";
    alert.informativeText = message.length > 0 ? message : @"This action cannot be undone.";
    NSButton *primary = [alert addButtonWithTitle:confirmButton.length > 0 ? confirmButton : @"Delete"];
    primary.keyEquivalent = @"\r";
    [alert addButtonWithTitle:@"Cancel"];
    void (^handler)(NSModalResponse) = ^(NSModalResponse response) {
        if (completion) {
            completion(response == NSAlertFirstButtonReturn);
        }
    };
    if (self.window) {
        [alert beginSheetModalForWindow:self.window completionHandler:handler];
    } else {
        handler([alert runModal]);
    }
}

- (void)saveDraft {
    [self saveContentWithStatus:@"draft" message:@"Draft saved." confirmationTitle:@"Draft Saved" confirmationAction:@"saved as a draft"];
}

- (void)publishContent {
    [self saveContentWithStatus:@"published" message:@"Content published." confirmationTitle:@"Published" confirmationAction:@"published"];
}

- (void)saveContentWithStatus:(NSString *)status {
    [self saveContentWithStatus:status message:@"Content saved." confirmationTitle:nil confirmationAction:nil];
}

- (void)updateContent {
    [self saveContentWithStatus:nil message:@"Content updated." confirmationTitle:@"Updated" confirmationAction:@"updated"];
}

- (NSString *)currentEditorMarkdown {
    if (self.markdownView.hasMarkedText) {
        [self.markdownView unmarkText];
    }
    NSString *textStorageString = self.markdownView.textStorage.string;
    if (textStorageString) {
        return textStorageString;
    }
    return self.markdownView.string ?: @"";
}

- (void)saveContentWithStatus:(NSString *)status message:(NSString *)message confirmationTitle:(NSString *)confirmationTitle confirmationAction:(NSString *)confirmationAction {
    [self saveContentWithStatus:status message:message confirmationTitle:confirmationTitle confirmationAction:confirmationAction quiet:NO];
}

- (BOOL)editorMarkdownMatches:(NSString *)markdown {
    NSString *current = self.markdownView.textStorage.string ?: self.markdownView.string ?: @"";
    return [TCMSMarkdownCompareString(current) isEqualToString:TCMSMarkdownCompareString(markdown)];
}

- (void)saveContentWithStatus:(NSString *)status message:(NSString *)message confirmationTitle:(NSString *)confirmationTitle confirmationAction:(NSString *)confirmationAction quiet:(BOOL)quiet {
    if (![self isContentSection] || !self.markdownView) {
        if (!quiet) {
            [self setStatus:@"Open Posts, Pages, or Home to save content."];
        }
        return;
    }

    BOOL isHome = [self.section isEqualToString:@"home"];
    NSMutableDictionary *item = [self editorPayloadItemWithStatus:status];
    NSString *submittedMarkdown = quiet
        ? (self.markdownView.textStorage.string ?: self.markdownView.string ?: @"")
        : [self currentEditorMarkdown];
    NSDictionary *body = @{
        @"original_slug": self.originalSlug ?: @"",
        @"slug": TCMSString(item[@"slug"]),
        @"markdown": submittedMarkdown,
        @"content": submittedMarkdown,
        @"body": submittedMarkdown,
        @"metadata": item
    };
    [self.client requestAction:isHome ? @"home.save" : @"content.save" query:@{} method:@"POST" body:body completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            if (!quiet) {
                [self setStatus:error.localizedDescription];
            }
            return;
        }
        NSMutableDictionary *savedItem = [json[@"item"] isKindOfClass:[NSDictionary class]] ? [json[@"item"] mutableCopy] : [item mutableCopy];
        NSString *serverMarkdown = TCMSString(savedItem[@"markdown"]);
        BOOL serverEchoedSubmittedMarkdown = [TCMSMarkdownCompareString(serverMarkdown) isEqualToString:TCMSMarkdownCompareString(submittedMarkdown)];
        BOOL editorStillMatchesSubmission = [self editorMarkdownMatches:submittedMarkdown];
        savedItem[@"markdown"] = editorStillMatchesSubmission
            ? (serverEchoedSubmittedMarkdown ? serverMarkdown : submittedMarkdown)
            : (self.markdownView.textStorage.string ?: self.markdownView.string ?: @"");
        self.editorItem = savedItem;
        self.editorMarkdown = TCMSString(savedItem[@"markdown"]);
        self.originalSlug = TCMSString(self.editorItem[@"slug"]);
        self.dirty = !serverEchoedSubmittedMarkdown || !editorStillMatchesSubmission;
        if (!quiet && editorStillMatchesSubmission) {
            [self loadEditorFields];
        }
        if (!quiet) {
            if (isHome) {
                [self refreshHomeContent];
            } else {
                [self refreshContentType:TCMSString(self.editorItem[@"type"]).length ? TCMSString(self.editorItem[@"type"]) : @"post"];
            }
            [self setStatus:serverEchoedSubmittedMarkdown ? (message ?: @"Content saved.") : @"Server response did not include the updated Markdown. Editor changes preserved."];
        }
        if (!quiet && serverEchoedSubmittedMarkdown && confirmationTitle.length > 0) {
            [self showConfirmationWithTitle:confirmationTitle message:[self confirmationMessageForItem:self.editorItem action:confirmationAction ?: @"saved"]];
        }
    }];
}

- (void)deleteContent {
    NSDictionary *item = [self.editorItem copy] ?: @{};
    NSString *slug = TCMSString(item[@"slug"]);
    if (slug.length == 0) {
        [self setStatus:@"Nothing selected to delete."];
        return;
    }
    NSString *kind = [self contentKindForItem:item capitalized:YES];
    NSString *title = [self contentTitleForItem:item];
    NSString *message = [NSString stringWithFormat:@"Delete \"%@\" from the server? This cannot be undone.", title];
    [self confirmDestructiveActionWithTitle:[NSString stringWithFormat:@"Delete %@?", kind] message:message confirmButton:@"Delete" completion:^(BOOL confirmed) {
        if (!confirmed) {
            return;
        }
        BOOL isHome = [self.section isEqualToString:@"home"];
        [self.client requestAction:isHome ? @"home.delete" : @"content.delete" query:@{} method:@"POST" body:@{@"slug": slug} completion:^(NSDictionary *json, NSError *error) {
            if (error) {
                [self setStatus:error.localizedDescription];
                return;
            }
            [self setStatus:@"Content deleted."];
            [self newContent];
            [self refreshCurrentSection];
            [self showConfirmationWithTitle:@"Deleted" message:[self confirmationMessageForItem:item action:@"deleted"]];
        }];
    }];
}

- (void)refreshMedia {
    [self.client requestAction:@"media.list" query:@{} method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSArray *items = [json[@"items"] isKindOfClass:[NSArray class]] ? json[@"items"] : @[];
        self.allTableItems = [NSMutableArray arrayWithArray:items];
        [self applyContentListPagination];
        [self setStatus:[self currentListStatusMessage]];
    }];
}

- (void)chooseAndUploadMediaWithCompletion:(void (^)(NSDictionary *item))completion {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseDirectories = NO;
    panel.canChooseFiles = YES;
    panel.allowsMultipleSelection = NO;
    if ([panel runModal] != NSModalResponseOK) {
        return;
    }
    [self.client uploadFile:panel.URL completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        NSDictionary *item = [json[@"item"] isKindOfClass:[NSDictionary class]] ? json[@"item"] : @{};
        completion(item);
    }];
}

- (void)uploadMedia {
    [self chooseAndUploadMediaWithCompletion:^(NSDictionary *item) {
        [self setStatus:@"Media uploaded."];
        [self refreshMedia];
    }];
}

- (void)uploadEditorMedia {
    if (![self isContentSection] || !self.markdownView) {
        [self setStatus:@"Open Posts, Pages, or Home to insert media."];
        return;
    }

    [self chooseAndUploadMediaWithCompletion:^(NSDictionary *item) {
        NSString *snippet = [self mediaMarkdownEmbedForItem:item];
        if (snippet.length == 0) {
            [self setStatus:@"Media uploaded, but no embed could be generated."];
            return;
        }
        [self insertMarkdownSnippet:snippet];
        [self setStatus:@"Media uploaded and inserted."];
    }];
}

- (NSURL *)absoluteURLForMediaItem:(NSDictionary *)item {
    NSString *url = TCMSString(item[@"url"]);
    if (url.length == 0) {
        url = TCMSString(item[@"path"]);
    }
    return [self.client absoluteURLForPath:url];
}

- (NSString *)publicURLPathForContentItem:(NSDictionary *)item {
    NSString *url = TCMSString(item[@"url"]);
    if (url.length > 0) {
        return url;
    }
    if ([TCMSString(item[@"type"]) isEqualToString:@"home"]) {
        return @"";
    }

    NSString *slug = TCMSString(item[@"slug"]);
    if (slug.length == 0) {
        return @"";
    }
    return [TCMSString(item[@"type"]) isEqualToString:@"page"]
        ? slug
        : [@"post/" stringByAppendingString:slug];
}

- (NSString *)URLPath:(NSString *)url bySettingQueryItem:(NSString *)name value:(NSString *)value {
    NSString *rawURL = TCMSString(url);
    NSString *rawName = TCMSString(name);
    NSString *rawValue = TCMSString(value);
    if (rawURL.length == 0 || rawName.length == 0 || rawValue.length == 0) {
        return rawURL;
    }

    NSURLComponents *components = [NSURLComponents componentsWithString:rawURL];
    if (!components) {
        return rawURL;
    }

    NSMutableArray<NSURLQueryItem *> *items = [NSMutableArray array];
    for (NSURLQueryItem *item in components.queryItems ?: @[]) {
        if (![item.name isEqualToString:rawName]) {
            [items addObject:item];
        }
    }
    [items addObject:[NSURLQueryItem queryItemWithName:rawName value:rawValue]];
    components.queryItems = items;
    return components.string ?: rawURL;
}

- (NSURL *)absoluteURLForContentItem:(NSDictionary *)item {
    NSString *status = [TCMSString(item[@"status"]) lowercaseString];
    BOOL needsPreviewURL = status.length > 0 && ![status isEqualToString:@"published"];
    NSString *url = @"";
    if (needsPreviewURL) {
        NSString *draftViewKey = [TCMSString(self.client.draftViewKey) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (draftViewKey.length > 0) {
            url = [self URLPath:[self publicURLPathForContentItem:item] bySettingQueryItem:@"key" value:draftViewKey];
        }
        if (url.length == 0) {
            url = TCMSString(item[@"preview_url"]);
        }
        if (url.length == 0) {
            return nil;
        }
    } else {
        url = [self publicURLPathForContentItem:item];
    }
    if (url.length == 0) {
        return nil;
    }
    return [self.client absoluteURLForPath:url];
}

- (NSString *)mediaEmbedURLForItem:(NSDictionary *)item {
    NSString *url = TCMSString(item[@"url"]);
    if (url.length == 0) {
        url = TCMSString(item[@"path"]);
    }
    return url;
}

- (NSString *)mediaTitleForItem:(NSDictionary *)item {
    NSString *name = TCMSString(item[@"name"]);
    if (name.length == 0) {
        name = TCMSString(item[@"path"]).lastPathComponent;
    }
    NSString *base = name.stringByDeletingPathExtension;
    return base.length > 0 ? base : name;
}

- (BOOL)mediaItem:(NSDictionary *)item hasMimePrefix:(NSString *)prefix extensions:(NSArray<NSString *> *)extensions {
    NSString *mime = [TCMSString(item[@"mime"]) lowercaseString];
    if ([mime hasPrefix:prefix]) {
        return YES;
    }
    NSString *extension = [[TCMSString(item[@"name"]).pathExtension lowercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (extension.length == 0) {
        extension = [[TCMSString(item[@"path"]).pathExtension lowercaseString] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    return [extensions containsObject:extension];
}

- (BOOL)isImageMediaItem:(NSDictionary *)item {
    return [self mediaItem:item hasMimePrefix:@"image/" extensions:@[@"avif", @"bmp", @"gif", @"jpeg", @"jpg", @"png", @"svg", @"webp"]];
}

- (BOOL)isVideoMediaItem:(NSDictionary *)item {
    return [self mediaItem:item hasMimePrefix:@"video/" extensions:@[@"m4v", @"mov", @"mp4", @"ogv", @"ogg", @"webm"]];
}

- (BOOL)isAudioMediaItem:(NSDictionary *)item {
    return [self mediaItem:item hasMimePrefix:@"audio/" extensions:@[@"aac", @"aif", @"aiff", @"flac", @"m4a", @"mp3", @"oga", @"ogg", @"wav", @"weba"]];
}

- (NSString *)markdownSafeLabel:(NSString *)value {
    NSString *label = [TCMSString(value) stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    label = [label stringByReplacingOccurrencesOfString:@"[" withString:@"("];
    label = [label stringByReplacingOccurrencesOfString:@"]" withString:@")"];
    return label.length > 0 ? label : @"media";
}

- (NSString *)shortcodeSafeValue:(NSString *)value {
    NSString *clean = [TCMSString(value) stringByReplacingOccurrencesOfString:@"\"" withString:@"%22"];
    clean = [clean stringByReplacingOccurrencesOfString:@"\n" withString:@""];
    return clean;
}

- (NSString *)mediaMarkdownEmbedForItem:(NSDictionary *)item {
    NSString *url = [self mediaEmbedURLForItem:item];
    if (url.length == 0) {
        return @"";
    }

    NSString *title = [self markdownSafeLabel:[self mediaTitleForItem:item]];
    if ([self isImageMediaItem:item]) {
        return [NSString stringWithFormat:@"![%@](%@)", title, url];
    }
    if ([self isVideoMediaItem:item]) {
        return [NSString stringWithFormat:@"[video file=\"%@\"]", [self shortcodeSafeValue:url]];
    }
    if ([self isAudioMediaItem:item]) {
        return [NSString stringWithFormat:@"<audio controls src=\"%@\"></audio>", [self shortcodeSafeValue:url]];
    }
    return [NSString stringWithFormat:@"[%@](%@)", title, url];
}

- (void)insertMarkdownSnippet:(NSString *)snippet {
    if (!self.markdownView || snippet.length == 0) {
        return;
    }

    NSString *current = self.markdownView.string ?: @"";
    NSRange range = self.markdownView.selectedRange;
    if (range.location == NSNotFound || range.location > current.length) {
        range = NSMakeRange(current.length, 0);
    } else if (NSMaxRange(range) > current.length) {
        range.length = current.length - range.location;
    }

    NSString *prefix = @"";
    NSString *suffix = @"";
    if (range.location > 0) {
        NSString *before = [current substringToIndex:range.location];
        if (![before hasSuffix:@"\n\n"]) {
            prefix = [before hasSuffix:@"\n"] ? @"\n" : @"\n\n";
        }
    }
    NSUInteger afterLocation = MIN(NSMaxRange(range), current.length);
    if (afterLocation < current.length) {
        NSString *after = [current substringFromIndex:afterLocation];
        if (![after hasPrefix:@"\n\n"]) {
            suffix = [after hasPrefix:@"\n"] ? @"\n" : @"\n\n";
        }
    } else {
        suffix = @"\n";
    }

    NSString *insert = [NSString stringWithFormat:@"%@%@%@", prefix, snippet, suffix];
    if ([self.markdownView shouldChangeTextInRange:range replacementString:insert]) {
        [self.markdownView.textStorage replaceCharactersInRange:range withString:insert];
        [self.markdownView didChangeText];
        [self.markdownView setSelectedRange:NSMakeRange(range.location + prefix.length + snippet.length, 0)];
    }
    [self.window makeFirstResponder:self.markdownView];
    [self markDirty];
}

- (void)configureMediaContextMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Media"];
    NSMenuItem *copyURL = [[NSMenuItem alloc] initWithTitle:@"Copy URL" action:@selector(copySelectedMediaURL:) keyEquivalent:@""];
    copyURL.target = self;
    [menu addItem:copyURL];
    NSMenuItem *copyEmbed = [[NSMenuItem alloc] initWithTitle:@"Copy Markdown Embed" action:@selector(copySelectedMediaEmbed:) keyEquivalent:@""];
    copyEmbed.target = self;
    [menu addItem:copyEmbed];
    [menu addItem:[NSMenuItem separatorItem]];
    NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"Open" action:@selector(openSelectedMedia:) keyEquivalent:@""];
    open.target = self;
    [menu addItem:open];
    self.tableView.menu = menu;
}

- (void)configureContentContextMenu {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Content"];
    NSMenuItem *copyURL = [[NSMenuItem alloc] initWithTitle:@"Copy Public URL" action:@selector(copySelectedContentURL:) keyEquivalent:@""];
    copyURL.target = self;
    [menu addItem:copyURL];
    NSMenuItem *open = [[NSMenuItem alloc] initWithTitle:@"Open" action:@selector(openSelectedContent:) keyEquivalent:@""];
    open.target = self;
    [menu addItem:open];
    self.tableView.menu = menu;
}

- (void)copyTextToPasteboard:(NSString *)text status:(NSString *)status {
    if (text.length == 0) {
        [self setStatus:@"Nothing to copy."];
        return;
    }
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    [pasteboard clearContents];
    [pasteboard setString:text forType:NSPasteboardTypeString];
    [self setStatus:status];
}

- (void)copySelectedMediaURL:(id)sender {
    NSDictionary *item = [self selectedTableItem];
    if (!item) {
        [self setStatus:@"Select a media item first."];
        return;
    }
    NSURL *url = [self absoluteURLForMediaItem:item];
    [self copyTextToPasteboard:url.absoluteString ?: [self mediaEmbedURLForItem:item] status:@"Media URL copied."];
}

- (void)copySelectedContentURL:(id)sender {
    NSDictionary *item = [self selectedTableItem];
    if (!item) {
        [self setStatus:@"Select a post, page, or homepage first."];
        return;
    }
    NSURL *url = [self absoluteURLForContentItem:item];
    if (!url) {
        [self setStatus:@"Draft view key is not configured in Settings or on the server."];
        return;
    }
    [self copyTextToPasteboard:url.absoluteString status:@"Content URL copied."];
}

- (void)openSelectedContent:(id)sender {
    NSDictionary *item = [self selectedTableItem];
    if (!item) {
        [self setStatus:@"Select a post, page, or homepage first."];
        return;
    }
    NSURL *url = [self absoluteURLForContentItem:item];
    if (!url) {
        [self setStatus:@"Draft view key is not configured in Settings or on the server."];
        return;
    }
    BOOL opened = [[NSWorkspace sharedWorkspace] openURL:url];
    [self setStatus:opened ? @"Content URL opened." : @"Could not open content URL."];
}

- (void)copySelectedMediaEmbed:(id)sender {
    NSDictionary *item = [self selectedTableItem];
    if (!item) {
        [self setStatus:@"Select a media item first."];
        return;
    }
    [self copyTextToPasteboard:[self mediaMarkdownEmbedForItem:item] status:@"Markdown embed copied."];
}

- (NSString *)mediaDetailForItem:(NSDictionary *)item {
    NSMutableArray *parts = [NSMutableArray array];
    NSString *mime = TCMSString(item[@"mime"]);
    NSString *size = TCMSFormatBytes(item[@"size"]);
    NSString *path = TCMSString(item[@"path"]);
    if (mime.length > 0) {
        [parts addObject:mime];
    }
    if (size.length > 0) {
        [parts addObject:size];
    }
    if (path.length > 0) {
        [parts addObject:path];
    }
    return [parts componentsJoinedByString:@"   "];
}

- (void)resetMediaPreview {
    [self.mediaPlayerView.player pause];
    self.mediaPlayerView.player = nil;
    self.mediaPlayerView.hidden = YES;
    self.mediaImageView.image = nil;
    self.mediaImageView.hidden = YES;
    self.mediaPreviewURLString = nil;
    self.openMediaButton.enabled = NO;
    self.mediaURLCopyButton.enabled = NO;
    self.mediaEmbedCopyButton.enabled = NO;
    self.mediaPreviewLabel.stringValue = @"No media selected";
    self.mediaDetailLabel.stringValue = @"";
    TCMSSetAccessibilityValue(self.mediaPreviewContainer, @"No media selected");
    TCMSSetAccessibilityValue(self.mediaPreviewLabel, @"No media selected");
    TCMSSetAccessibilityValue(self.mediaDetailLabel, @"");
}

- (void)previewMediaItem:(NSDictionary *)item {
    NSURL *url = [self absoluteURLForMediaItem:item];
    if (!url) {
        [self resetMediaPreview];
        [self setStatus:@"That media item does not have a usable URL."];
        return;
    }

    NSString *mime = [TCMSString(item[@"mime"]) lowercaseString];
    NSString *urlString = url.absoluteString ?: @"";
    self.mediaPreviewURLString = urlString;
    self.openMediaButton.enabled = YES;
    self.mediaURLCopyButton.enabled = YES;
    self.mediaEmbedCopyButton.enabled = YES;
    NSString *mediaName = TCMSString(item[@"name"]).length ? TCMSString(item[@"name"]) : url.lastPathComponent;
    self.mediaPreviewLabel.stringValue = mediaName;
    self.mediaDetailLabel.stringValue = [self mediaDetailForItem:item];
    TCMSSetAccessibilityValue(self.mediaPreviewContainer, [NSString stringWithFormat:@"%@. %@", mediaName, self.mediaDetailLabel.stringValue]);
    TCMSSetAccessibilityValue(self.mediaPreviewLabel, mediaName);
    TCMSSetAccessibilityValue(self.mediaDetailLabel, self.mediaDetailLabel.stringValue);
    self.mediaImageView.image = nil;
    self.mediaImageView.hidden = YES;
    [self.mediaPlayerView.player pause];
    self.mediaPlayerView.player = nil;
    self.mediaPlayerView.hidden = YES;

    if ([mime hasPrefix:@"image/"]) {
        self.mediaImageView.hidden = NO;
        TCMSSetAccessibility(self.mediaImageView, [NSString stringWithFormat:@"Image preview for %@", mediaName], nil);
        [self setStatus:@"Loading image preview."];
        [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            NSImage *image = data.length > 0 ? [[NSImage alloc] initWithData:data] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                if (![self.mediaPreviewURLString isEqualToString:urlString]) {
                    return;
                }
                if (image) {
                    self.mediaImageView.image = image;
                    [self setStatus:@"Image preview ready."];
                } else {
                    self.mediaImageView.hidden = YES;
                    [self setStatus:error.localizedDescription ?: @"Unable to load image preview."];
                }
            });
        }] resume];
        return;
    }

    if ([mime hasPrefix:@"video/"] || [mime hasPrefix:@"audio/"]) {
        AVPlayer *player = [AVPlayer playerWithURL:url];
        self.mediaPlayerView.player = player;
        self.mediaPlayerView.hidden = NO;
        TCMSSetAccessibility(self.mediaPlayerView, [mime hasPrefix:@"audio/"] ? [NSString stringWithFormat:@"Audio player for %@", mediaName] : [NSString stringWithFormat:@"Video player for %@", mediaName], nil);
        [self setStatus:[mime hasPrefix:@"audio/"] ? @"Audio ready to play." : @"Video ready to play."];
        return;
    }

    [self setStatus:@"Preview unavailable for this file type. Use Open to view it."];
}

- (void)openSelectedMedia:(id)sender {
    NSDictionary *item = [self selectedTableItem];
    if (!item) {
        [self setStatus:@"Select a media item first."];
        return;
    }

    NSURL *url = [self absoluteURLForMediaItem:item];
    if (!url) {
        [self setStatus:@"That media item does not have a usable URL."];
        return;
    }

    [NSWorkspace.sharedWorkspace openURL:url];
}

- (void)refreshComments {
    NSString *status = self.commentStatusPopup.titleOfSelectedItem ?: @"pending";
    NSDictionary *query = [status isEqualToString:@"all"] ? @{} : @{@"status": status};
    [self.client requestAction:@"comments.list" query:query method:@"GET" body:nil completion:^(NSDictionary *json, NSError *error) {
        if (error) {
            [self setStatus:error.localizedDescription];
            return;
        }
        self.tableItems = [NSMutableArray arrayWithArray:json[@"items"] ?: @[]];
        [self.tableView reloadData];
        NSString *status = self.commentStatusPopup.titleOfSelectedItem ?: @"pending";
        NSString *message = [NSString stringWithFormat:@"Showing %ld %@ comments.", (long)self.tableItems.count, status];
        TCMSSetAccessibilityValue(self.tableView, message);
        [self setStatus:message];
    }];
}

- (NSDictionary *)selectedTableItem {
    NSInteger row = self.tableView.selectedRow;
    if (row < 0 || row >= self.tableItems.count) {
        return nil;
    }
    return self.tableItems[row];
}

- (void)approveComment { [self setSelectedCommentStatus:@"approved"]; }
- (void)pendingComment { [self setSelectedCommentStatus:@"pending"]; }
- (void)spamComment { [self setSelectedCommentStatus:@"spam"]; }

- (void)setSelectedCommentStatus:(NSString *)status {
    NSDictionary *comment = [self selectedTableItem];
    if (!comment) {
        [self setStatus:@"Select a comment first."];
        return;
    }
    [self.client requestAction:@"comments.status" query:@{} method:@"POST" body:@{@"id": comment[@"id"], @"status": status} completion:^(NSDictionary *json, NSError *error) {
        [self setStatus:error ? error.localizedDescription : @"Comment updated."];
        if (!error) {
            [self refreshComments];
        }
    }];
}

- (void)deleteComment {
    NSDictionary *comment = [self selectedTableItem];
    if (!comment) {
        [self setStatus:@"Select a comment first."];
        return;
    }
    [self.client requestAction:@"comments.delete" query:@{} method:@"POST" body:@{@"id": comment[@"id"]} completion:^(NSDictionary *json, NSError *error) {
        [self setStatus:error ? error.localizedDescription : @"Comment deleted."];
        if (!error) {
            [self refreshComments];
        }
    }];
}

- (void)controlTextDidChange:(NSNotification *)obj {
    [self markDirty];
}

- (void)textDidChange:(NSNotification *)notification {
    if (notification.object == self.siteRawTextView) {
        [self applyRawSiteSettingsToGUIIfValid];
        return;
    }
    [self markDirty];
}

- (void)markDirty {
    self.dirty = YES;
}

- (void)startAutosaveTimer {
    [self.autosaveTimer invalidate];
    NSInteger interval = MAX(10, [NSUserDefaults.standardUserDefaults integerForKey:@"autosaveInterval"] ?: 30);
    self.autosaveTimer = [NSTimer scheduledTimerWithTimeInterval:interval target:self selector:@selector(autosave) userInfo:nil repeats:YES];
}

- (void)autosave {
    if (!self.dirty || !self.markdownView) {
        return;
    }
    [self saveLocalDraft];
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"remoteAutosave"]) {
        [self saveContentWithStatus:@"draft" message:nil confirmationTitle:nil confirmationAction:nil quiet:YES];
    }
}

- (void)saveLocalDraft {
    NSMutableDictionary *item = [self editorPayloadItemWithStatus:nil];
    NSDictionary *record = @{
        @"server": self.client.baseURLString ?: @"",
        @"saved_at": [[NSDate date] description],
        @"item": item,
        @"markdown": self.markdownView.string ?: @""
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingPrettyPrinted error:nil];
    if (!data) {
        return;
    }
    NSURL *base = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [base URLByAppendingPathComponent:@"TCMS/Drafts" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *name = TCMSString(item[@"slug"]).length ? TCMSString(item[@"slug"]) : TCMSString(item[@"title"]);
    name = [name stringByReplacingOccurrencesOfString:@"[^A-Za-z0-9._-]+" withString:@"-" options:NSRegularExpressionSearch range:NSMakeRange(0, name.length)];
    NSURL *file = [[folder URLByAppendingPathComponent:name.length ? name : @"untitled"] URLByAppendingPathExtension:@"json"];
    [data writeToURL:file atomically:YES];
}

- (void)setStatus:(NSString *)message {
    self.statusLabel.stringValue = message ?: @"";
    TCMSSetAccessibilityValue(self.statusLabel, message ?: @"");
    [self announceAccessibilityMessage:message ?: @""];
}

@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSApplication *application = NSApplication.sharedApplication;
        TCMSAppDelegate *delegate = [TCMSAppDelegate new];
        application.delegate = delegate;
        [application setActivationPolicy:NSApplicationActivationPolicyRegular];
        [application run];
    }
    return 0;
}
