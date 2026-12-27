#import <UIKit/UIKit.h>
#import <CarPlay/CarPlay.h>
#import <objc/runtime.h>

static NSString * const kLCCarPlaySceneRole = @"CPTemplateApplicationSceneSessionRoleApplication";

@interface LCCarPlaySceneDelegate : NSObject <CPTemplateApplicationSceneDelegate, CPMapTemplateDelegate>
@property (nonatomic, strong) CPInterfaceController *interfaceController;
@end

@interface LCCarPlayAppDelegateHook : NSObject
@end

@implementation LCCarPlayAppDelegateHook

+ (void)load {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = NSClassFromString(@"AppDelegate");
        if (!cls) {
            // fallback: scan loaded classes for an AppDelegate-like class implementing the scene config selector
            int count = objc_getClassList(NULL, 0);
            if (count > 0) {
                Class *classes = (Class *)malloc(sizeof(Class) * count);
                objc_getClassList(classes, count);
                SEL probe = NSSelectorFromString(@"application:configurationForConnectingSceneSession:options:");
                for (int i = 0; i < count; i++) {
                    const char *name = class_getName(classes[i]);
                    if (name && strstr(name, "AppDelegate") && class_getInstanceMethod(classes[i], probe)) {
                        cls = classes[i];
                        break;
                    }
                }
                free(classes);
            }
        }
        if (!cls) {
            NSLog(@"[LCCarPlay] AppDelegate not found; CarPlay scene will rely on Info.plist configuration");
            return;
        }
        SEL origSel = NSSelectorFromString(@"application:configurationForConnectingSceneSession:options:");
        SEL swizSel = @selector(lc_carplay_configurationForConnectingSceneSession:options:);
        Method origMethod = class_getInstanceMethod(cls, origSel);
        Method swizMethod = class_getInstanceMethod(self, swizSel);
        if (!origMethod || !swizMethod) {
            NSLog(@"[LCCarPlay] scene configuration selector not found");
            return;
        }
        class_addMethod(cls, swizSel, method_getImplementation(swizMethod), method_getTypeEncoding(swizMethod));
        Method addedMethod = class_getInstanceMethod(cls, swizSel);
        method_exchangeImplementations(origMethod, addedMethod);
        NSLog(@"[LCCarPlay] swizzled %@ scene configuration", cls);
    });
}

- (UISceneConfiguration *)lc_carplay_configurationForConnectingSceneSession:(UISceneSession *)session options:(UIScene.ConnectionOptions *)options {
    NSString *role = session.role ?: @"";
    if ([role isEqualToString:kLCCarPlaySceneRole] || [role containsString:@"CPTemplateApplicationSceneSessionRoleApplication"]) {
        UISceneConfiguration *config = [UISceneConfiguration configurationWithName:@"CarPlay" sessionRole:session.role];
        config.delegateClass = NSClassFromString(@"LCCarPlaySceneDelegate");
        NSLog(@"[LCCarPlay] providing CarPlay scene configuration for role %@ delegate %@", role, config.delegateClass);
        return config;
    }
    return [self lc_carplay_configurationForConnectingSceneSession:session options:options];
}

@end

@implementation LCCarPlaySceneDelegate

- (void)templateApplicationScene:(CPTemplateApplicationScene *)templateApplicationScene didConnectInterfaceController:(CPInterfaceController *)interfaceController {
    NSLog(@"[LCCarPlay] didConnectInterfaceController");
    self.interfaceController = interfaceController;
    [self installRootTemplate];
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)templateApplicationScene didDisconnectInterfaceController:(CPInterfaceController *)interfaceController {
    NSLog(@"[LCCarPlay] didDisconnectInterfaceController");
    if (self.interfaceController == interfaceController) {
        self.interfaceController = nil;
    }
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)templateApplicationScene didConnectInterfaceController:(CPInterfaceController *)interfaceController toWindow:(CPWindow *)window {
    NSLog(@"[LCCarPlay] didConnectInterfaceController:toWindow:");
    self.interfaceController = interfaceController;
    [self installRootTemplate];
}

- (void)templateApplicationScene:(CPTemplateApplicationScene *)templateApplicationScene didDisconnectInterfaceController:(CPInterfaceController *)interfaceController fromWindow:(CPWindow *)window {
    if (self.interfaceController == interfaceController) {
        self.interfaceController = nil;
    }
}

- (void)openURLString:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
            NSLog(@"[LCCarPlay] openURL %@ -> %d", urlString, success);
        }];
    });
}

- (void)installRootTemplate {
    if (!self.interfaceController) return;

    CPMapTemplate *mapTemplate = [[CPMapTemplate alloc] init];
    mapTemplate.mapDelegate = self;
    mapTemplate.guidanceBackgroundColor = UIColor.systemIndigoColor;

    __weak typeof(self) weakSelf = self;
    CPBarButton *appsButton = [[CPBarButton alloc] initWithTitle:@"应用" handler:^(CPBarButton *button) {
        [weakSelf showAppList];
    }];
    CPBarButton *refreshButton = [[CPBarButton alloc] initWithTitle:@"刷新" handler:^(CPBarButton *button) {
        [weakSelf installRootTemplate];
    }];
    mapTemplate.leadingNavigationBarButtons = @[appsButton];
    mapTemplate.trailingNavigationBarButtons = @[refreshButton];

    CPMapButton *openButton = [[CPMapButton alloc] initWithHandler:^(CPMapButton *button) {
        [weakSelf openURLString:@"livecontainer://"];
    }];
    if (@available(iOS 13.0, *)) {
        openButton.image = [UIImage systemImageNamed:@"square.grid.2x2.fill"];
        openButton.focusedImage = [UIImage systemImageNamed:@"square.grid.2x2.fill"];
    }
    mapTemplate.mapButtons = @[openButton];

    [self.interfaceController setRootTemplate:mapTemplate animated:YES completion:^(BOOL finished, NSError * _Nullable error) {
        if (error) {
            NSLog(@"[LCCarPlay] setRootTemplate error: %@", error);
        } else {
            NSLog(@"[LCCarPlay] root map template installed");
        }
    }];
}

- (void)showAppList {
    if (!self.interfaceController) return;
    __weak typeof(self) weakSelf = self;

    CPListItem *openItem = [[CPListItem alloc] initWithText:@"打开 LiveContainer" detailText:@"切回手机端 LiveContainer" image:[UIImage systemImageNamed:@"square.grid.2x2.fill"]];
    openItem.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completionBlock) {
        [weakSelf openURLString:@"livecontainer://"];
        if (completionBlock) completionBlock();
    };

    CPListItem *refreshItem = [[CPListItem alloc] initWithText:@"刷新 CarPlay 页面" detailText:@"重新载入模板" image:[UIImage systemImageNamed:@"arrow.clockwise"]];
    refreshItem.handler = ^(id<CPSelectableListItem> item, dispatch_block_t completionBlock) {
        if (completionBlock) completionBlock();
        [weakSelf installRootTemplate];
    };

    CPListSection *section = [[CPListSection alloc] initWithItems:@[openItem, refreshItem] header:@"CarPlay 控制" sectionIndexTitle:nil];
    CPListTemplate *listTemplate = [[CPListTemplate alloc] initWithTitle:@"LiveContainer" sections:@[section]];
    listTemplate.delegate = self;
    [self.interfaceController pushTemplate:listTemplate animated:YES completion:^(BOOL finished, NSError * _Nullable error) {
        if (error) {
            NSLog(@"[LCCarPlay] pushTemplate error: %@", error);
        }
    }];
}

#pragma mark - CPMapTemplateDelegate (optional callbacks, kept for logging)

- (void)mapTemplate:(CPMapTemplate *)mapTemplate startedTrip:(CPTrip *)trip usingRouteChoice:(CPRouteChoice *)routeChoice {
    NSLog(@"[LCCarPlay] map startedTrip");
}

- (void)mapTemplate:(CPMapTemplate *)mapTemplate didEndNavigationWithReason:(CPNavigationEndReason)reason {
    NSLog(@"[LCCarPlay] navigation ended reason=%ld", (long)reason);
}

@end
