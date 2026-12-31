#import "MHMinimalBrowserController+Settings.h"
#import "MHMinimalBrowserController+Updates.h"

#import "MHSystemSupport.h"

#import <QuartzCore/QuartzCore.h>

#import "MHAppIcon.h"
#import "MHAppearance.h"
#import "MHContentBlocker.h"
#import "MHDesktopSites.h"
#import "MHEdgeArrowView.h"
#import "MHErrorView.h"
#import "MHLoadingLine.h"
#import "MHMenuView.h"
#import "MHPanelView.h"
#import "MHPreferences.h"
#import "MHRunningMark.h"
#import "MHSearchEngine.h"
#import "MHSettingsView.h"
#import "MHSiteIconStore.h"
#import "MHSnapshotStore.h"
#import "MHSnapshotView.h"
#import "MHTab.h"
#import "MHTabList.h"
#import "MHTabStore.h"
#import "MHVisitStore.h"
#import "MHWelcomeView.h"

#include "MHLayerTree.h"

using namespace mh::browser;

#if __IPHONE_OS_VERSION_MAX_ALLOWED < 70000
@protocol UILayoutSupport <NSObject>
@property (nonatomic, readonly) CGFloat length;
@end

@interface UIViewController (LayoutGuides)
@property (nonatomic, readonly, retain) id<UILayoutSupport> topLayoutGuide;
@end

@interface UIViewController (StatusBarAppearance)
- (void)setNeedsStatusBarAppearanceUpdate;
@end

#endif

namespace {

constexpr CGFloat kBarHeight = 48;
constexpr CGFloat kBottomBarHeight = 44;
constexpr CGFloat kTabStripHeight = 38;
constexpr CGFloat kPillHeight = 36;
constexpr CGFloat kPillTextInset = 14;
constexpr CGFloat kPillButtonWidth = 40;
constexpr CGFloat kSideInset = 8;
constexpr CGFloat kFullscreenExitSize = 40;
constexpr CGFloat kFullscreenPinchScale = 0.75f;
constexpr NSTimeInterval kFullscreenExitTime = 3;
constexpr CGFloat kMaskWidth = 24;
constexpr CGFloat kPrivateLabelHeight = 13;
constexpr CGFloat kPrivateLabelFontSize = 10;
constexpr CGFloat kToolbarItemWhite = 0.35f;
constexpr CGFloat kLightToolbarItemWhite = 0.6f;
constexpr CGFloat kButtonWidth = 44;
constexpr CGFloat kCancelButtonWidth = 84;
constexpr CGFloat kFontSize = 16;
constexpr CGFloat kLoadingLineHeight = 2;
constexpr CGFloat kWideLayoutWidth = 460;
constexpr CGFloat kSnapshotWidth = 160;
constexpr CGFloat kMaximumSnapshotHeight = 280;
constexpr CGFloat kPressTolerance = 10;
constexpr CGFloat kFoundSideInset = 20;
constexpr NSTimeInterval kPressDuration = 0.5;
constexpr NSTimeInterval kLayoutDuration = 0.2;
constexpr NSTimeInterval kBarSettleTime = 0.15;
constexpr NSTimeInterval kSavingTaskDuration = 3;
constexpr NSTimeInterval kSuggestionDelay = 0.12;
constexpr NSTimeInterval kArticleDelay = 0.3;
constexpr NSInteger kBookmarksPanel = 1;
constexpr NSInteger kHistoryPanel = 2;
constexpr NSInteger kDownloadsPanel = 4;
constexpr NSUInteger kMaximumTabSuggestions = 3;
constexpr NSUInteger kMaximumSuggestions = 12;
constexpr NSUInteger kMaximumShownVisits = 300;
constexpr NSUInteger kMaximumFrequentSites = 8;
constexpr UIStatusBarStyle kLightStatusBar = static_cast<UIStatusBarStyle>(1);
NSString* const kFixedBarsKey = @"MatterhornFixedBars";

BOOL isTablet()
{
    return UI_USER_INTERFACE_IDIOM() == UIUserInterfaceIdiomPad;
}

NSString* displayedAddress(NSString* address)
{
    NSString* host = [[NSURL URLWithString:address] host];
    if (![host length])
        return address;
    return [host hasPrefix:@"www."] ? [host substringFromIndex:4] : host;
}

void setGlyphs(UIButton* button, UIImage* (*glyph)(UIColor*))
{
    [button setImage:glyph(textColor()) forState:UIControlStateNormal];
    [button setImage:glyph(secondaryTextColor()) forState:UIControlStateHighlighted];
    [button setImage:glyph(disabledColor()) forState:UIControlStateDisabled];
}

BOOL containsText(NSString* text, NSString* wanted)
{
    return text && [text rangeOfString:wanted options:NSCaseInsensitiveSearch].location != NSNotFound;
}

BOOL isWebAddress(NSString* address)
{
    return [address hasPrefix:@"http://"] || [address hasPrefix:@"https://"];
}

NSString* stringFromText(const mh::Vector<char>& text)
{
    return [[[NSString alloc] initWithBytes:text.data() length:text.size() encoding:NSUTF8StringEncoding] autorelease];
}

NSString* stringFromUrl(const mh::net::Url& url)
{
    const mh::StringView text = url.href();
    return [[[NSString alloc] initWithBytes:text.data() length:text.length() encoding:NSUTF8StringEncoding] autorelease];
}

void selectWholeText(UITextField* field)
{
    if (![field respondsToSelector:@selector(setSelectedTextRange:)]) {
        if ([field respondsToSelector:@selector(selectAll:)])
            [field selectAll:nil];
        return;
    }
    field.selectedTextRange = [field textRangeFromPosition:field.beginningOfDocument toPosition:field.endOfDocument];
}

NSString* libraryPath(NSSearchPathDirectory directory, NSString* name)
{
    NSString* library = [NSSearchPathForDirectoriesInDomains(directory, NSUserDomainMask, YES) objectAtIndex:0];
    return [[library stringByAppendingPathComponent:@"Matterhorn"] stringByAppendingPathComponent:name];
}

void replaceString(NSString*& target, NSString* value)
{
    NSString* copy = [value copy];
    [target release];
    target = copy;
}

NSArray* listEntries(NSArray* visits)
{
    NSMutableArray* entries = [NSMutableArray arrayWithCapacity:[visits count]];
    for (MHVisit* visit in visits)
        [entries addObject:[MHListEntry entryWithTitle:visit.title detail:visit.address value:visit]];
    return entries;
}

NSArray* listEntriesWithIcons(NSArray* visits)
{
    NSArray* entries = listEntries(visits);
    for (MHListEntry* entry in entries)
        entry.iconAddress = entry.detail;
    return entries;
}

}

@interface MHBrowserController (MatterhornChrome)

- (UIToolbar*)createInputToolbar;
- (UIReturnKeyType)returnKeyForInputType:(NSString*)type;
- (NSString*)defaultDialogCancelTitle;
- (void)presentDialogWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle input:(NSString*)input;
- (void)finishDialogAccepted:(BOOL)accepted input:(NSString*)input;
- (void)dismissDialog;
- (NSString*)questionForPermission:(mh::device::PermissionTopic)topic;
- (NSString*)allowTitle;
- (NSString*)refuseTitle;
- (void)applyMessage:(mh::app::HostMessage&)message;
- (void)applyState:(const mh::app::PageState&)state;
- (void)clearContent;
- (void)presentTilesIfVisibleComplete;
- (void)updateToolbar;
- (void)goBack:(id)sender;
- (void)goForward:(id)sender;
- (void)pageOffsetFrom:(CGPoint*)minimum to:(CGPoint*)maximum;
- (void)reload:(id)sender;
- (void)finishPan;
- (void)updateTiles;
- (void)updateViewportScroll;
- (void)reportScroll:(BOOL)force;
- (void)resetContent:(const mh::app::PageState&)state address:(NSString*)address;
- (void)keyboardChanged:(NSNotification*)notification;
- (void)applicationDidEnterBackground:(NSNotification*)notification;
- (void)applicationWillEnterForeground:(NSNotification*)notification;
- (mh::page::Screen)currentScreen;

@end

@interface MHMinimalBrowserController ()

- (UIButton*)buttonWithAction:(SEL)action;
- (CGFloat)topBarTravel;
- (CGFloat)bottomBarTravel;
- (BOOL)canHideBars;
- (void)placeBars;
- (void)sendScreen;
- (void)moveBarsTo:(CGFloat)hidden;
- (void)settleBarsTo:(CGFloat)hidden;
- (void)settleBars;
- (void)barFrame:(CADisplayLink*)link;
- (void)finishBarMotion;
- (void)showBarsAtOnce;
- (void)revealBars;
- (void)toggleBarHiding;
- (void)createListViews;
- (void)removeListViews;
- (void)applyAppearance;
- (void)colorPlaceholder;
- (void)chooseAppearance:(NSNumber*)light;
- (void)showInterfaceText;
- (void)rebuildListViews;
- (void)layoutChrome;
- (void)layoutChromeAnimated;
- (BOOL)isWide;
- (CGFloat)topInset;
- (void)showCommittedAddress;
- (void)selectAddress;
- (void)cancelEditing;
- (void)addressChanged;
- (void)updateSuggestions;
- (NSString*)currentAddress;
- (void)updatePageMarks;
- (void)updateBookmarkMark;
- (void)updateStartView;
- (void)captureSnapshot;
- (void)openNewTab;
- (void)openOrdinaryTab;
- (void)openPrivateTab;
- (void)openTabConfidential:(BOOL)confidential;
- (void)showStartViewIfBlank;
- (BOOL)openHeldPage;
- (void)showFindBar;
- (void)closeFindBar;
- (void)showFound:(const mh::app::HostMessage&)message;
- (void)showPressed:(const mh::app::HostMessage&)message;
- (void)takePress;
- (void)showPressedText:(const mh::app::HostMessage&)message;
- (void)copyPressedText;
- (void)offerDownload:(const mh::app::HostMessage&)message;
- (void)acceptOfferedDownload;
- (void)requestRemovalOfDownload:(MHDownload*)download;
- (void)removeRequestedDownload;
- (void)showTabs;
- (void)showMenu;
- (void)presentMenu;
- (void)showArticle:(const mh::app::HostMessage&)message;
- (MHMenuItem*)readerItem;
- (void)toggleReader;
- (void)setReaderShown:(BOOL)shown;
- (void)toggleBookmark;
- (void)toggleAdBlocking;
- (void)reopenLastClosedTab;
- (void)showBookmarks;
- (void)showHistory;
- (void)showDownloads;
- (NSArray*)downloadEntries;
- (void)openFileAtPath:(NSString*)path;
- (void)downloadPressedLink;
- (void)shareAddress;
- (void)copyAddress;
- (void)mailAddress;
- (void)showMenuItems:(NSArray*)items anchor:(CGRect)anchor;
- (void)showMenuItems:(NSArray*)items title:(NSString*)title anchor:(CGRect)anchor;
- (void)presentPanel:(UIView*)panel;
- (void)showPanelWithTitle:(NSString*)title emptyText:(NSString*)emptyText entries:(NSArray*)entries;
- (void)closePanel;
- (void)confirm:(NSString*)question message:(NSString*)message button:(NSString*)button action:(SEL)action;
- (void)confirm:(NSString*)question message:(NSString*)message button:(NSString*)button input:(NSString*)input action:(SEL)action;
- (void)clearHistory;
- (void)hideFrequentSite:(NSString*)address;
- (void)clearSiteData;
- (void)closeAllTabs;
- (void)cancelPress;
- (void)pressLasted;
- (void)showPressedTarget:(const mh::page::PageTarget&)target;
- (void)openPressedLink;
- (void)copyPressedLink;
- (void)openPressedImage;
- (void)savePressedImage;
- (void)saveImageData:(const mh::Vector<mh::u8>&)data;
- (void)image:(UIImage*)image didFinishSavingWithError:(NSError*)error contextInfo:(void*)context;
- (void)showNotice:(NSString*)text;
- (void)presentDialog:(MHDialogView*)dialog;
- (void)finishSavingTask;
- (void)finishSavingTaskWhenIdle;
- (void)finishWelcome;
- (void)edgeSwiped;
- (void)hideEdgeArrow;

@end

@implementation MHMinimalBrowserController

- (id)init
{
    const BOOL welcomeNeeded = [MHWelcomeView isNeeded];
    self = [super init];
    if (!self)
        return nil;
    _welcomeNeeded = welcomeNeeded;
    [self setToolbarBackgroundColor:baseColor() separatorColor:barColor() buttonColor:textColor()];
    _savingTask = UIBackgroundTaskInvalid;
    _keyboardTop = CGFLOAT_MAX;
    _contentBlocker = [[MHContentBlocker alloc] initWithPath:[[NSBundle mainBundle] pathForResource:@"blocked_hosts" ofType:@"bin"]];
    _host->setRequestFilter([_contentBlocker requestFilter]);
    NSString* directory = [libraryPath(NSLibraryDirectory, @"Tabs.plist") stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    _interrupted = [MHRunningMark startAtPath:libraryPath(NSLibraryDirectory, @"Running")];
    _pageZoom = static_cast<float>([MHPreferences pageZoom]) / 100;
    _fixedBars = [[NSUserDefaults standardUserDefaults] boolForKey:kFixedBarsKey];
    NSString* documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) objectAtIndex:0];
    _downloads = [[MHDownloads alloc] initWithHost:_host directory:[documents stringByAppendingPathComponent:@"Downloads"] listPath:libraryPath(NSLibraryDirectory, @"Downloads.plist")];
    _downloads.delegate = self;
    _host->setOffersDownloads(true);
    _visitStore = [[MHVisitStore alloc] initWithPath:libraryPath(NSLibraryDirectory, @"History.sqlite")];
    _snapshotStore = [[MHSnapshotStore alloc] initWithDirectory:libraryPath(NSCachesDirectory, @"Snapshots")];
    MHTabStore* store = [[MHTabStore alloc] initWithPath:libraryPath(NSLibraryDirectory, @"Tabs.plist")];
    _session = [[MHTabSession alloc] initWithHost:_host store:store];
    _session.delegate = self;
    [store release];
    _desktopSites = [[MHDesktopSites alloc] initWithHost:_host earlierTabs:[_session.tabList.tabs arrayByAddingObjectsFromArray:_session.tabList.closedTabs]];
    [_snapshotStore removeSnapshotsExceptInTabList:_session.tabList];
    return self;
}

- (void)dealloc
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self shutdown];
    _session.delegate = nil;
    [_session release];
    _session = nil;
    [_contentBlocker release];
    [_desktopSites release];
    _settingsView.target = nil;
    [_settingsView release];
    _downloads.delegate = nil;
    [_downloads release];
    _fileViewer.delegate = nil;
    [_fileViewer release];
    [_fullscreenExit release];
    [_fullscreenPinch release];
    _edgeSwipe.delegate = nil;
    [_edgeSwipe release];
    [_edgeArrow release];
    [_welcomeView release];
    _tabStrip.delegate = nil;
    _startView.startDelegate = nil;
    _suggestionList.delegate = nil;
    _panelList.delegate = nil;
    _confirmation.delegate = nil;
    [_confirmation release];
    _pageDialog.delegate = nil;
    [_pageDialog release];
    _updateDialog.delegate = nil;
    [_updateDialog release];
    _updater.delegate = nil;
    [_updater release];
    [_maskView release];
    [_privateLabel release];
    [_offeredDownload release];
    [_removedDownload release];
    [_pressedText release];
    _findBar.delegate = nil;
    [_findBar release];
    _readerBar.delegate = nil;
    [_readerBar release];
    [_menuView release];
    [_privacyCover release];
    [_visitStore release];
    [_snapshotStore release];
    [_tabStrip release];
    [_tabsPanel release];
    [_panel release];
    [_panelList release];
    [_suggestionList release];
    [_errorView release];
    [_coverView release];
    [_addressPill release];
    [_barSeparator release];
    [_statusCover release];
    [_barLink invalidate];
    [_lockView release];
    [_cancelButton release];
    [_newTabButton release];
    [_tabsButton release];
    [_menuButton release];
    [_bookmarkButton release];
    [_editingShade release];
    [_loadingLine release];
    [_startView release];
    [_sharePopover release];
    [_bookmarkAddress release];
    [_pressedLink release];
    [_pressedImage release];
    [super dealloc];
}

- (UIButton*)buttonWithAction:(SEL)action
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_topBar addSubview:button];
    return button;
}

- (void)loadView
{
    [super loadView];
    UIView* root = self.view;
    _scrollView.indicatorStyle = UIScrollViewIndicatorStyleDefault;
    _scrollView.autoresizingMask = UIViewAutoresizingNone;
    _fixedViewport.autoresizingMask = UIViewAutoresizingNone;
    _toolbar.autoresizingMask = UIViewAutoresizingNone;
    _topBar.autoresizingMask = UIViewAutoresizingNone;
    _topBar.clipsToBounds = YES;

    _coverView = [[MHSnapshotView alloc] initWithFrame:CGRectZero];
    _coverView.hidden = YES;
    [root insertSubview:_coverView aboveSubview:_fixedViewport];
    _errorView = [[MHErrorView alloc] initWithTarget:self retryAction:@selector(reload:)];
    _errorView.hidden = YES;
    [root insertSubview:_errorView aboveSubview:_coverView];

    _editingShade = [[UIControl alloc] initWithFrame:CGRectZero];
    _editingShade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6f];
    _editingShade.alpha = 0;
    [_editingShade addTarget:self action:@selector(cancelEditing) forControlEvents:UIControlEventTouchDown];
    [root addSubview:_editingShade];
    [root bringSubviewToFront:_topBar];

    _addressPill = [[UIView alloc] initWithFrame:CGRectZero];
    roundCorners(_addressPill.layer, kPillHeight / 2);
    [_topBar insertSubview:_addressPill belowSubview:_addressField];
    _lockView = [[UIImageView alloc] initWithFrame:CGRectZero];
    _lockView.contentMode = UIViewContentModeCenter;
    [_topBar addSubview:_lockView];
    _maskView = [[UIImageView alloc] initWithImage:nil];
    _maskView.contentMode = UIViewContentModeCenter;
    _maskView.hidden = YES;
    [_topBar addSubview:_maskView];
    _privateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _privateLabel.backgroundColor = [UIColor clearColor];
    _privateLabel.textAlignment = NSTextAlignmentCenter;
    _privateLabel.font = [UIFont systemFontOfSize:kPrivateLabelFontSize];
    _privateLabel.hidden = YES;
    [_topBar addSubview:_privateLabel];

    _addressField.autoresizingMask = UIViewAutoresizingNone;
    _addressField.borderStyle = UITextBorderStyleNone;
    _addressField.backgroundColor = [UIColor clearColor];
    _addressField.font = [UIFont systemFontOfSize:kFontSize];
    _addressField.textAlignment = NSTextAlignmentCenter;
    [_addressField addTarget:self action:@selector(addressChanged) forControlEvents:UIControlEventEditingChanged];
    _addressField.returnKeyType = UIReturnKeyDefault;

    for (UIButton* button in [NSArray arrayWithObjects:_backButton, _forwardButton, _reloadButton, _stopButton, nil])
        button.autoresizingMask = UIViewAutoresizingNone;
    _newTabButton = [[self buttonWithAction:@selector(openNewTab)] retain];
    _tabsButton = [[self buttonWithAction:@selector(showTabs)] retain];
    _menuButton = [[self buttonWithAction:@selector(showMenu)] retain];
    _bookmarkButton = [[self buttonWithAction:@selector(toggleBookmark)] retain];

    _cancelButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    _cancelButton.titleLabel.font = [UIFont systemFontOfSize:kFontSize];
    [_cancelButton addTarget:self action:@selector(cancelEditing) forControlEvents:UIControlEventTouchUpInside];
    [_topBar addSubview:_cancelButton];

    _barSeparator = [[UIView alloc] initWithFrame:CGRectZero];
    [_topBar addSubview:_barSeparator];
    _loadingLine = [[MHLoadingLine alloc] initWithFrame:CGRectZero];
    [_topBar addSubview:_loadingLine];
    _statusCover = [[UIView alloc] initWithFrame:CGRectZero];
    [root addSubview:_statusCover];
    [self createListViews];
    [self showInterfaceText];
    [self applyAppearance];

    _edgeSwipe = [[MHEdgeSwipeRecognizer alloc] initWithTarget:self action:@selector(edgeSwiped)];
    _edgeSwipe.delegate = self;
    [root addGestureRecognizer:_edgeSwipe];
    if (_welcomeNeeded) {
        _welcomeView = [[MHWelcomeView alloc] initWithContentBlocker:_contentBlocker target:self startAction:@selector(finishWelcome)];
        _welcomeView.frame = root.bounds;
        [root addSubview:_welcomeView];
    }

    [self updateToolbar];
    if (_started)
        [_session startHoldingPage:_interrupted];
    [self tabSessionDidSelectTab:_session];
    [self tabSessionDidChangeTabs:_session];
    [self layoutChrome];
    if (!_interrupted)
        [self openHomeIfBlank];
    _interrupted = NO;
    [self startUpdater];
}

- (void)showInterfaceText
{
    _privateLabel.text = NSLocalizedString(@"Private", nil);
    [self colorPlaceholder];
    [_cancelButton setTitle:NSLocalizedString(@"Cancel", nil) forState:UIControlStateNormal];
    _backButton.accessibilityLabel = NSLocalizedString(@"Back", nil);
    _forwardButton.accessibilityLabel = NSLocalizedString(@"Forward", nil);
    _reloadButton.accessibilityLabel = NSLocalizedString(@"Reload", nil);
    _stopButton.accessibilityLabel = NSLocalizedString(@"Stop", nil);
    _newTabButton.accessibilityLabel = NSLocalizedString(@"New tab", nil);
    _tabsButton.accessibilityLabel = NSLocalizedString(@"Tabs", nil);
    _menuButton.accessibilityLabel = NSLocalizedString(@"Menu", nil);
    _bookmarkButton.accessibilityLabel = NSLocalizedString(@"Bookmark", nil);
    _fullscreenExit.accessibilityLabel = NSLocalizedString(@"Exit full screen", nil);
    [_errorView showText];
}

- (void)createListViews
{
    _startView = [[MHStartView alloc] initWithFrame:CGRectZero];
    _startView.startDelegate = self;
    [self.view insertSubview:_startView aboveSubview:_errorView];
    _suggestionList = [[MHEntryListView alloc] initWithFrame:CGRectZero emptyText:nil];
    _suggestionList.delegate = self;
    _suggestionList.hidden = YES;
    [self.view insertSubview:_suggestionList belowSubview:_topBar];
    if (isTablet()) {
        _tabStrip = [[MHTabStripView alloc] initWithFrame:CGRectZero tabList:_session.tabList];
        _tabStrip.delegate = self;
        [_topBar addSubview:_tabStrip];
    }
}

- (void)removeListViews
{
    _startView.startDelegate = nil;
    [_startView removeFromSuperview];
    [_startView release];
    _suggestionList.delegate = nil;
    [_suggestionList removeFromSuperview];
    [_suggestionList release];
    _tabStrip.delegate = nil;
    [_tabStrip removeFromSuperview];
    [_tabStrip release];
    _tabStrip = nil;
}

- (void)applyAppearance
{
    [self setToolbarBackgroundColor:baseColor() separatorColor:barColor() buttonColor:textColor()];
    for (UIView* view in [NSArray arrayWithObjects:self.view, _scrollView, _topBar, _coverView, _statusCover, nil])
        view.backgroundColor = baseColor();
    _barSeparator.backgroundColor = barColor();
    _addressPill.backgroundColor = _session.tabList.selectedTab.confidential ? privateColor() : barColor();
    _maskView.image = maskGlyph(textColor());
    _privateLabel.textColor = textColor();
    _addressField.textColor = textColor();
    _addressField.keyboardAppearance = keyboardAppearance();
    [self colorPlaceholder];
    useNeutralInputColors(_addressField);
    setGlyphs(_backButton, &backGlyph);
    setGlyphs(_forwardButton, &forwardGlyph);
    setGlyphs(_reloadButton, &reloadGlyph);
    setGlyphs(_stopButton, &stopGlyph);
    setGlyphs(_newTabButton, &addGlyph);
    setGlyphs(_menuButton, &menuGlyph);
    [_bookmarkButton setImage:starGlyph(secondaryTextColor(), true) forState:UIControlStateHighlighted];
    [_cancelButton setTitleColor:textColor() forState:UIControlStateNormal];
    [_cancelButton setTitleColor:secondaryTextColor() forState:UIControlStateHighlighted];
    [_errorView applyAppearance];
    [_loadingLine applyAppearance];
    if ([self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)])
        [self setNeedsStatusBarAppearanceUpdate];
    else
        [[UIApplication sharedApplication] setStatusBarStyle:lightAppearance() ? UIStatusBarStyleDefault : UIStatusBarStyleBlackOpaque];
}

- (void)colorPlaceholder
{
    NSString* text = NSLocalizedString(@"Search or enter address", nil);
    _addressField.placeholder = nil;
    if ([_addressField respondsToSelector:@selector(setAttributedPlaceholder:)])
        _addressField.attributedPlaceholder = [[[NSAttributedString alloc] initWithString:text
            attributes:[NSDictionary dictionaryWithObject:secondaryTextColor() forKey:NSForegroundColorAttributeName]] autorelease];
    else
        _addressField.placeholder = text;
}

- (void)chooseAppearance:(NSNumber*)light
{
    if ([light boolValue] == lightAppearance())
        return;
    setLightAppearance([light boolValue]);
    [MHAppIcon followAppearance];
    self.view.window.backgroundColor = baseColor();
    [self closeFindBar];
    [self applyAppearance];
    [self rebuildListViews];
    [self rebuildSettings];
}

- (void)changeInterfaceText
{
    [self closeFindBar];
    [self sendScreen];
    [self showInterfaceText];
    [self rebuildListViews];
    [self rebuildSettings];
}

- (void)rebuildListViews
{
    [self removeListViews];
    [self createListViews];
    [self updateStartView];
    _startView.hidden = _startView.hidden || !_errorView.hidden;
    [self updatePageMarks];
    [self updateBookmarkMark];
    _shownTabCount = 0;
    [self tabSessionDidChangeTabs:_session];
    if (_readerBar) {
        [self setReaderShown:NO];
        [self setReaderShown:YES];
    }
    [self layoutChrome];
}

- (BOOL)usesLightControls
{
    return lightAppearance();
}

- (void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self layoutChrome];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    [self layoutChrome];
}

- (void)willAnimateRotationToInterfaceOrientation:(UIInterfaceOrientation)orientation duration:(NSTimeInterval)duration
{
    [self showBarsAtOnce];
    [super willAnimateRotationToInterfaceOrientation:orientation duration:duration];
    [self layoutChrome];
}

- (UIStatusBarStyle)preferredStatusBarStyle
{
    return lightAppearance() ? UIStatusBarStyleDefault : kLightStatusBar;
}

- (mh::page::Screen)currentScreen
{
    mh::page::Screen screen = [super currentScreen];
    screen.darkColorScheme = !lightAppearance();
    screen.preferences = [MHPreferences pagePreferences];
    NSString* language = NSLocalizedString(@"Language code", nil);
    if ([language isEqualToString:@"ru"])
        screen.preferences.language = mh::dom::InterfaceLanguage::Russian;
    else if ([language isEqualToString:@"uk"])
        screen.preferences.language = mh::dom::InterfaceLanguage::Ukrainian;
    if (_fullscreen)
        return screen;
    const CGFloat travel = [self topBarTravel] + [self bottomBarTravel];
    screen.height = static_cast<float>(_scrollView.bounds.size.height - [self revealedHeight]) / _pageZoom;
    screen.coveredHeight = _fixedBars ? 0 : static_cast<float>(travel) / _pageZoom;
    screen.revealedHeight = _barsSettled ? static_cast<float>(travel) / _pageZoom : 0;
    return screen;
}

- (BOOL)isWide
{
    return isTablet() || self.view.bounds.size.width >= kWideLayoutWidth;
}

- (CGFloat)topInset
{
    return [self respondsToSelector:@selector(topLayoutGuide)] ? self.topLayoutGuide.length : 0;
}

- (CGFloat)topBarTravel
{
    return kBarHeight + (isTablet() ? kTabStripHeight : 0);
}

- (CGFloat)bottomBarTravel
{
    return [self isWide] ? 0 : kBottomBarHeight;
}

- (CGFloat)hiddenBarHeight
{
    return _hiddenBar;
}

- (CGFloat)revealedHeight
{
    const CGFloat travel = [self topBarTravel];
    return _hiddenBar * (travel + [self bottomBarTravel]) / travel;
}

- (CGFloat)unsettledHeight
{
    return _barsSettled ? [self revealedHeight] - [self topBarTravel] - [self bottomBarTravel] : [self revealedHeight];
}

- (BOOL)canHideBars
{
    if (_fixedBars || !_hasContent || _fullscreen || _addressEditing || _findBar || _pagePinching || _inputSession || _keyboardTop != CGFLOAT_MAX)
        return NO;
    const CGFloat shown = _scrollView.bounds.size.height - [self revealedHeight];
    return _scrollView.contentSize.height > shown + [self topBarTravel] + [self bottomBarTravel];
}

- (void)placeBars
{
    const CGSize size = self.view.bounds.size;
    const CGFloat barBottom = [self topInset] + [self topBarTravel];
    const CGFloat bottomTravel = [self bottomBarTravel];
    const CGFloat pageTop = barBottom - _hiddenBar;
    const CGFloat pageBottom = size.height - bottomTravel + _hiddenBar * bottomTravel / [self topBarTravel];
    _topBar.frame = CGRectMake(0, -_hiddenBar, size.width, barBottom);
    _toolbar.frame = CGRectMake(0, pageBottom, size.width, kBottomBarHeight);
    const CGRect page = _fullscreen ? self.view.bounds : CGRectMake(0, pageTop, size.width, MAX(0, pageBottom - pageTop));
    if (CGRectEqualToRect(_scrollView.frame, page))
        return;
    _scrollView.frame = page;
    _fixedViewport.frame = page;
}

- (void)moveBarsTo:(CGFloat)hidden
{
    if (hidden == _hiddenBar)
        return;
    _hiddenBar = hidden;
    [self placeBars];
    if (!_hasContent)
        return;
    [self updateViewportScroll];
    const CGFloat maximum = MAX(0, _scrollView.contentSize.height - _scrollView.bounds.size.height);
    CGPoint offset = _scrollView.contentOffset;
    if (offset.y > maximum) {
        offset.y = maximum;
        [_scrollView setContentOffset:offset animated:NO];
        if (!_pan.scroller)
            _panOffset.y = offset.y;
    }
    [self updateTiles];
}

- (CGFloat)consumeVerticalPan:(CGFloat)distance
{
    if (distance == 0 || (distance > 0 && ![self canHideBars]))
        return distance;
    const CGFloat wanted = MAX(0, MIN([self topBarTravel], _hiddenBar + distance));
    const CGFloat hidden = floorf(wanted * _screenScale + 0.5f) / _screenScale;
    const CGFloat moved = hidden - _hiddenBar;
    if (moved == 0)
        return wanted == _hiddenBar ? distance : 0;
    [_barLink invalidate];
    _barLink = nil;
    [self moveBarsTo:hidden];
    return fabs(moved) >= fabs(distance) ? 0 : distance - moved;
}

- (void)finishPan
{
    [super finishPan];
    [self settleBars];
}

- (void)settleBars
{
    if (_barLink || _panScrolling)
        return;
    const CGFloat travel = [self topBarTravel];
    [self settleBarsTo:_hiddenBar * 2 >= travel && [self canHideBars] ? travel : 0];
}

- (void)settleBarsTo:(CGFloat)hidden
{
    [_barLink invalidate];
    _barLink = nil;
    if (hidden == _hiddenBar) {
        [self finishBarMotion];
        return;
    }
    _barStart = _hiddenBar;
    _barTarget = hidden;
    _barStartTime = 0;
    _barLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(barFrame:)];
    [_barLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)barFrame:(CADisplayLink*)link
{
    if (_barStartTime == 0)
        _barStartTime = link.timestamp - link.duration;
    const CGFloat share = MIN(1, (link.timestamp - _barStartTime) / kBarSettleTime);
    const CGFloat hidden = _barStart + (_barTarget - _barStart) * share * (2 - share);
    [self moveBarsTo:floorf(hidden * _screenScale + 0.5f) / _screenScale];
    if (share < 1)
        return;
    [_barLink invalidate];
    _barLink = nil;
    [self finishBarMotion];
}

- (void)finishBarMotion
{
    const BOOL settled = _hiddenBar == [self topBarTravel];
    if (settled == _barsSettled)
        return;
    _barsSettled = settled;
    [self sendScreen];
    [self reportScroll:YES];
}

- (void)showBarsAtOnce
{
    [_barLink invalidate];
    _barLink = nil;
    [self moveBarsTo:0];
    [self finishBarMotion];
}

- (void)revealBars
{
    if (_hiddenBar > 0 || _barLink)
        [self settleBarsTo:0];
}

- (BOOL)scrollViewShouldScrollToTop:(UIScrollView*)scrollView
{
    [self revealBars];
    return [super scrollViewShouldScrollToTop:scrollView];
}

- (void)resetContent:(const mh::app::PageState&)state address:(NSString*)address
{
    if (state.documentId != _documentId)
        [self showBarsAtOnce];
    [super resetContent:state address:address];
    if (_hiddenBar > 0 && !_barLink && !_panScrolling && ![self canHideBars])
        [self revealBars];
}

- (void)toggleBarHiding
{
    _fixedBars = !_fixedBars;
    [[NSUserDefaults standardUserDefaults] setBool:_fixedBars forKey:kFixedBarsKey];
    [self showBarsAtOnce];
    [self sendScreen];
}

- (BOOL)prefersStatusBarHidden
{
    return _fullscreen;
}

- (void)createFullscreenControls
{
    _fullscreenExit = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
    [_fullscreenExit setImage:closeGlyph([UIColor whiteColor]) forState:UIControlStateNormal];
    _fullscreenExit.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6f];
    _fullscreenExit.layer.cornerRadius = kFullscreenExitSize / 2;
    _fullscreenExit.accessibilityLabel = NSLocalizedString(@"Exit full screen", nil);
    _fullscreenExit.alpha = 0;
    [_fullscreenExit addTarget:self action:@selector(leaveFullscreen) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_fullscreenExit];
    if ([self.view respondsToSelector:@selector(addGestureRecognizer:)]) {
        _fullscreenPinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(fullscreenPinched:)];
        _fullscreenPinch.cancelsTouchesInView = NO;
        _fullscreenPinch.enabled = NO;
        [self.view addGestureRecognizer:_fullscreenPinch];
    }
}

- (void)setFullscreen:(BOOL)fullscreen
{
    if (_fullscreen == fullscreen) {
        [super setFullscreen:fullscreen];
        return;
    }
    if (!_fullscreenExit)
        [self createFullscreenControls];
    [_addressField resignFirstResponder];
    [self closeFindBar];
    [self showBarsAtOnce];
    _fullscreen = fullscreen;
    _fullscreenPinch.enabled = fullscreen;
    if ([self respondsToSelector:@selector(setNeedsStatusBarAppearanceUpdate)]) {
        [self setNeedsStatusBarAppearanceUpdate];
    } else {
        [[UIApplication sharedApplication] setStatusBarHidden:fullscreen withAnimation:UIStatusBarAnimationNone];
        if (self.view.superview == self.view.window)
            self.view.frame = [UIScreen mainScreen].applicationFrame;
    }
    [self layoutChrome];
    [super setFullscreen:fullscreen];
    if (fullscreen)
        [self showFullscreenExit];
    else
        [self hideFullscreenExit];
}

- (void)leaveFullscreen
{
    if (_fullscreen)
        [self setFullscreen:NO];
}

- (void)fullscreenPinched:(UIPinchGestureRecognizer*)pinch
{
    if (pinch.state == UIGestureRecognizerStateEnded && pinch.scale < kFullscreenPinchScale)
        [self leaveFullscreen];
}

- (void)showFullscreenExit
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideFullscreenExit) object:nil];
    [self.view bringSubviewToFront:_fullscreenExit];
    [UIView animateWithDuration:kLayoutDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ _fullscreenExit.alpha = 1; } completion:nil];
    [self performSelector:@selector(hideFullscreenExit) withObject:nil afterDelay:kFullscreenExitTime];
}

- (void)hideFullscreenExit
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(hideFullscreenExit) object:nil];
    [UIView animateWithDuration:kLayoutDuration animations:^{ _fullscreenExit.alpha = 0; }];
}

- (void)layoutChrome
{
    const CGSize size = self.view.bounds.size;
    const BOOL tablet = isTablet();
    const BOOL wide = [self isWide];
    const CGFloat stripTop = [self topInset];
    const CGFloat top = stripTop + (tablet ? kTabStripHeight : 0);
    const CGFloat barBottom = top + kBarHeight;
    const CGFloat pageBottom = wide ? size.height : size.height - kBottomBarHeight;
    const CGFloat separatorHeight = 1 / _screenScale;
    const BOOL showsPageAction = !_addressEditing && (_hasContent || _loading);
    const BOOL showsSideButtons = tablet || !_addressEditing;

    [self placeBars];
    _statusCover.frame = CGRectMake(0, 0, size.width, stripTop);
    _statusCover.hidden = _fullscreen;
    _topBar.hidden = _fullscreen;
    _fullscreenExit.frame = CGRectMake(kSideInset, kSideInset, kFullscreenExitSize, kFullscreenExitSize);
    _findBar.frame = CGRectMake(0, top, size.width, kBarHeight);
    _readerBar.frame = _addressEditing ? CGRectZero : CGRectMake(0, top, size.width, kBarHeight);
    _welcomeView.topInset = stripTop;
    _toolbar.hidden = wide || _fullscreen;
    _tabStrip.frame = CGRectMake(0, stripTop, size.width, kTabStripHeight);
    _barSeparator.frame = CGRectMake(0, barBottom - separatorHeight, size.width, separatorHeight);
    _loadingLine.frame = CGRectMake(0, barBottom - kLoadingLineHeight, size.width, kLoadingLineHeight);

    UIView* buttonParent = wide ? _topBar : _toolbar;
    for (UIButton* button in [NSArray arrayWithObjects:_backButton, _forwardButton, _newTabButton, _tabsButton, _menuButton, nil]) {
        if (button.superview != buttonParent)
            [buttonParent addSubview:button];
    }
    if (_reloadButton.superview != _topBar) {
        [_topBar addSubview:_reloadButton];
        [_topBar addSubview:_stopButton];
    }

    CGFloat leading = kSideInset;
    CGFloat trailing = kSideInset;
    if (wide) {
        const CGFloat alpha = showsSideButtons ? 1 : 0;
        _backButton.frame = CGRectMake(0, top, kButtonWidth, kBarHeight);
        _forwardButton.frame = CGRectMake(kButtonWidth, top, kButtonWidth, kBarHeight);
        _menuButton.frame = CGRectMake(size.width - kButtonWidth, top, kButtonWidth, kBarHeight);
        _tabsButton.frame = CGRectMake(size.width - kButtonWidth * 2, top, kButtonWidth, kBarHeight);
        _backButton.alpha = alpha;
        _forwardButton.alpha = alpha;
        _menuButton.alpha = _addressEditing ? 0 : 1;
        _tabsButton.alpha = _menuButton.alpha;
        if (showsSideButtons)
            leading = kButtonWidth * (tablet ? 3 : 2);
        trailing = kButtonWidth * (tablet ? 1 : 2);
    } else {
        const CGFloat step = size.width / 5;
        CGFloat x = 0;
        for (UIButton* button in [NSArray arrayWithObjects:_backButton, _forwardButton, _newTabButton, _tabsButton, _menuButton, nil]) {
            button.frame = CGRectMake(floorf(x), 0, floorf(step), kBottomBarHeight);
            button.alpha = 1;
            x += step;
        }
    }
    _newTabButton.hidden = wide;
    _tabsButton.hidden = tablet;
    if (_addressEditing)
        trailing = kCancelButtonWidth;

    const CGRect pill = CGRectMake(leading, top + (kBarHeight - kPillHeight) / 2, size.width - leading - trailing, kPillHeight);
    _addressPill.frame = pill;
    const BOOL showsLock = !_addressEditing && _lockView.image != nil;
    const BOOL confidential = !_maskView.hidden;
    const CGFloat maskSpace = confidential ? kMaskWidth : 0;
    _maskView.frame = CGRectMake(pill.origin.x + kSideInset, pill.origin.y, kMaskWidth, kPillHeight);
    _lockView.frame = CGRectMake(pill.origin.x + maskSpace, pill.origin.y, kPillButtonWidth, kPillHeight);
    _lockView.alpha = showsLock ? 1 : 0;
    const BOOL showsPillButton = showsPageAction && (!tablet || !_bookmarkButton.hidden);
    const CGFloat fieldInset = maskSpace + (_addressEditing ? kPillTextInset : showsLock || showsPillButton ? kPillButtonWidth : kPillTextInset);
    const CGFloat fieldTrailingInset = _addressEditing ? kSideInset : fieldInset;
    const CGFloat captionHeight = confidential && !_addressEditing ? kPrivateLabelHeight : 0;
    _addressField.frame = CGRectMake(pill.origin.x + fieldInset, pill.origin.y, pill.size.width - fieldInset - fieldTrailingInset, kPillHeight - captionHeight);
    _privateLabel.frame = CGRectMake(_addressField.frame.origin.x, CGRectGetMaxY(pill) - kPrivateLabelHeight - 1, _addressField.frame.size.width, kPrivateLabelHeight);
    _privateLabel.alpha = _addressEditing ? 0 : 1;

    const CGRect pillButton = CGRectMake(CGRectGetMaxX(pill) - kPillButtonWidth, top, kPillButtonWidth, kBarHeight);
    const CGRect pageAction = tablet ? CGRectMake(kButtonWidth * 2, top, kButtonWidth, kBarHeight) : pillButton;
    _reloadButton.frame = pageAction;
    _stopButton.frame = pageAction;
    _reloadButton.alpha = tablet || showsPageAction ? 1 : 0;
    _stopButton.alpha = _reloadButton.alpha;
    _bookmarkButton.frame = pillButton;
    _bookmarkButton.alpha = tablet && !_addressEditing ? 1 : 0;
    _cancelButton.frame = CGRectMake(size.width - kCancelButtonWidth, top, kCancelButtonWidth, kBarHeight);
    _cancelButton.alpha = _addressEditing ? 1 : 0;

    const CGRect page = _fullscreen ? self.view.bounds : CGRectMake(0, barBottom, size.width, MAX(0, pageBottom - barBottom));
    _startView.frame = page;
    _errorView.frame = page;
    _coverView.frame = page;
    _editingShade.frame = CGRectMake(0, barBottom, size.width, MAX(0, size.height - barBottom));
    _editingShade.alpha = _addressEditing ? 1 : 0;
    _suggestionList.frame = CGRectMake(0, barBottom, size.width, MAX(0, MIN(size.height, _keyboardTop) - barBottom));
    [self sendScreen];
}

- (void)sendScreen
{
    const mh::page::Screen screen = [self currentScreen];
    if (!_started || screen == _sentScreen)
        return;
    _sentScreen = screen;
    _host->setScreen(screen);
}

- (void)layoutChromeAnimated
{
    [UIView animateWithDuration:kLayoutDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ [self layoutChrome]; } completion:nil];
}

- (void)updateToolbar
{
    [super updateToolbar];
    if (_loading)
        [self revealBars];
    [_loadingLine setRunning:_loading];
}

- (void)applyMessage:(mh::app::HostMessage&)message
{
    switch (message.type) {
    case mh::app::MessageType::TabOpened:
    case mh::app::MessageType::TabActivated:
    case mh::app::MessageType::TabUpdated:
    case mh::app::MessageType::TabClosed:
        [_session applyMessage:message];
        break;
    case mh::app::MessageType::MemoryLow:
        [_session unloadBackgroundTabs];
        break;
    case mh::app::MessageType::Target:
        if (_pressing && message.targetRequest == _targetRequest)
            [self showPressed:message];
        break;
    case mh::app::MessageType::Image:
        [self saveImageData:message.image];
        break;
    case mh::app::MessageType::Icon:
        [[MHSiteIconStore sharedStore] keepIconData:[NSData dataWithBytes:message.image.data() length:message.image.size()] ofAddress:stringFromText(message.text)];
        break;
    case mh::app::MessageType::Download:
        [_downloads applyState:message.download];
        break;
    case mh::app::MessageType::Update:
        [_updater applyState:message.update];
        break;
    case mh::app::MessageType::Persisted:
        [_updater stateWasSaved];
        break;
    case mh::app::MessageType::DownloadRequested:
        [self offerDownload:message];
        break;
    case mh::app::MessageType::Found:
        if (_findBar && message.findRequest == _findRequest)
            [self showFound:message];
        break;
    case mh::app::MessageType::Article:
        if (message.articleRequest == _articleRequest)
            [self showArticle:message];
        break;
    default:
        [super applyMessage:message];
        break;
    }
}

- (void)applyState:(const mh::app::PageState&)state
{
    if (![_session showsTabOfState:state])
        return;
    const BOOL hadPageAction = _hasContent || _loading;
    [super applyState:state];
    _reloadButton.enabled = _hasContent;
    if (!_addressEditing)
        _addressField.text = displayedAddress(_addressField.text);
    if (_hasContent || _loading)
        _startView.hidden = YES;
    if (!state.loading) {
        const BOOL failed = [MHErrorView explainsError:state.error];
        if (failed && _errorView.hidden)
            [_errorView showError:state.error address:_committedAddress];
        _errorView.hidden = !failed;
    }
    [self setReaderShown:state.showsReader && _hasContent];
    [self showStartViewIfBlank];
    if (_findBar && _documentId != _findDocument) {
        _findDocument = _documentId;
        [_findBar clearCount];
    }
    [self updatePageMarks];
    if (hadPageAction != (_hasContent || _loading))
        [self layoutChromeAnimated];
}

- (void)presentTilesIfVisibleComplete
{
    const BOOL pending = _presentationPending;
    [super presentTilesIfVisibleComplete];
    if (!pending || _presentationPending || _coverView.hidden)
        return;
    _coverView.hidden = YES;
    _coverView.image = nil;
}

- (NSString*)currentAddress
{
    NSString* address = [_committedAddress length] ? _committedAddress : [_session.tabList.selectedTab currentEntry].address;
    return isWebAddress(address) ? address : nil;
}

- (void)updatePageMarks
{
    NSString* address = [self currentAddress];
    UIImage* lock = nil;
    if (address && _errorView.hidden)
        lock = lockGlyph(secondaryTextColor(), [address hasPrefix:@"https://"]);
    const BOOL lockChanged = !lock != !_lockView.image;
    _lockView.image = lock;
    if (address != _bookmarkAddress && ![address isEqualToString:_bookmarkAddress]) {
        replaceString(_bookmarkAddress, address);
        [self updateBookmarkMark];
    }
    if (lockChanged)
        [self layoutChrome];
}

- (void)updateBookmarkMark
{
    _bookmarkButton.hidden = !_bookmarkAddress;
    const BOOL bookmarked = _bookmarkAddress && [_visitStore isBookmarked:_bookmarkAddress];
    [_bookmarkButton setImage:starGlyph(bookmarked ? textColor() : secondaryTextColor(), bookmarked) forState:UIControlStateNormal];
}

- (void)updateStartView
{
    MHTabList* tabs = _session.tabList;
    const BOOL blank = !_hasContent && !_loading && ![tabs.selectedTab.history count];
    if (blank && tabs.selectedTab.confidential)
        [_startView showPrivateNoteWithBookmarks:[_visitStore bookmarks]];
    else if (blank)
        [_startView showBookmarks:[_visitStore bookmarks] frequentSites:[_visitStore frequentSitesWithLimit:kMaximumFrequentSites] closedTabs:tabs.closedTabs];
    _startView.hidden = !blank;
}

- (void)showStartViewIfBlank
{
    if (_hasContent || _loading || !_startView.hidden || !_errorView.hidden || [_session.tabList.selectedTab.history count])
        return;
    _coverView.hidden = YES;
    _coverView.image = nil;
    if (!_addressEditing)
        _addressField.text = nil;
    [self updateStartView];
}

- (void)captureSnapshot
{
    if (isTablet() || !_hasContent || !_coverView.hidden || !_errorView.hidden)
        return;
    const CGSize page = _scrollView.bounds.size;
    if (page.width <= 0)
        return;
    const CGFloat scale = kSnapshotWidth / page.width;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(kSnapshotWidth, MIN(ceilf(page.height * scale), kMaximumSnapshotHeight)), YES, 0);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextScaleCTM(context, scale, scale);
    CGContextSaveGState(context);
    const CGPoint offset = _scrollView.bounds.origin;
    CGContextTranslateCTM(context, -offset.x, -offset.y);
    [_scrollView.layer renderInContext:context];
    CGContextRestoreGState(context);
    [_fixedViewport.layer renderInContext:context];
    UIImage* image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [_snapshotStore keepSnapshot:image ofTab:_session.tabList.selectedTab];
}

- (void)tabSessionWillLeaveSelectedTab:(MHTabSession*)session
{
    [self leaveFullscreen];
    [self cancelPress];
    [_addressField resignFirstResponder];
    [self closeFindBar];
    [self captureSnapshot];
}

- (void)tabSessionDidSelectTab:(MHTabSession*)session
{
    MHTab* tab = session.tabList.selectedTab;
    [self showBarsAtOnce];
    [self clearContent];
    [self setReaderShown:NO];
    _addressPill.backgroundColor = tab.confidential ? privateColor() : barColor();
    _maskView.hidden = !tab.confidential;
    _privateLabel.hidden = !tab.confidential;
    _loading = tab.loading;
    [UIApplication sharedApplication].networkActivityIndicatorVisible = _loading;
    [self updateToolbar];
    _reloadButton.enabled = NO;
    _backButton.enabled = !tab.held && tab.historyIndex > 0;
    _forwardButton.enabled = !tab.held && tab.historyIndex + 1 < [tab.history count];
    if (tab.held)
        [_errorView showInterruptedAddress:[tab currentEntry].address];
    _errorView.hidden = !tab.held;
    _addressField.text = displayedAddress([tab currentEntry].address);
    _coverView.hidden = ![tab.history count];
    _coverView.image = _coverView.hidden || isTablet() ? nil : [_snapshotStore snapshotOfTab:tab];
    [self updateStartView];
    [self updatePageMarks];
    [self layoutChrome];
}

- (void)tabSessionDidChangeTabs:(MHTabSession*)session
{
    [_tabStrip reloadTabs];
    [_tabsPanel reloadTabs];
    if (![session.tabList hasConfidentialTabs])
        [_desktopSites forgetConfidentialChoices];
    [self showStartViewIfBlank];
    const NSUInteger count = [session.tabList.tabs count];
    if (count == _shownTabCount)
        return;
    _shownTabCount = count;
    [_tabsButton setImage:tabCountGlyph(textColor(), count) forState:UIControlStateNormal];
    [_tabsButton setImage:tabCountGlyph(secondaryTextColor(), count) forState:UIControlStateHighlighted];
    _tabsButton.accessibilityValue = [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(count)];
}

- (void)tabSession:(MHTabSession*)session didVisitAddress:(NSString*)address title:(NSString*)title inTab:(MHTab*)tab
{
    [_visitStore recordVisitToAddress:address title:title];
    if ([[MHSiteIconStore sharedStore] requestsIconOfAddress:address])
        _host->fetchIcon(tab.engineTab);
}

- (void)tabSession:(MHTabSession*)session didRetitleAddress:(NSString*)address title:(NSString*)title
{
    [_visitStore setTitle:title ofVisitToAddress:address];
}

- (void)tabStrip:(MHTabStripView*)tabStrip didSelectTab:(MHTab*)tab
{
    [_session selectTab:tab];
}

- (void)tabStrip:(MHTabStripView*)tabStrip didCloseTab:(MHTab*)tab
{
    [_session closeTab:tab];
    [self openHomeIfBlank];
}

- (void)tabStripDidRequestNewTab:(MHTabStripView*)tabStrip
{
    [self openNewTab];
}

- (void)openTabConfidential:(BOOL)confidential
{
    [_session openTabConfidential:confidential];
    if (!confidential && [MHPreferences homeAddress])
        [self openHome];
    else
        [_addressField becomeFirstResponder];
}

- (void)openNewTab
{
    [self openTabConfidential:_session.tabList.selectedTab.confidential];
}

- (void)openOrdinaryTab
{
    [self openTabConfidential:NO];
}

- (void)openPrivateTab
{
    [self openTabConfidential:YES];
}

- (void)openAddress:(NSString*)address
{
    NSString* input = [address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![input length])
        return;
    if (![MHSearchEngine isAddress:input]) {
        NSString* search = [[MHSearchEngine selectedEngine] addressForQuery:input];
        if (search)
            input = search;
    }
    [self openHeldPage];
    [super openAddress:input];
}

- (BOOL)openHeldPage
{
    if (![_session openHeldPage])
        return NO;
    _errorView.hidden = YES;
    return YES;
}

- (void)reload:(id)sender
{
    if (![self openHeldPage])
        [super reload:sender];
}

- (void)openNotificationTab:(uint32_t)tab address:(NSString*)address
{
    [self skipWelcome];
    if (![_session selectEngineTab:tab] && [address length])
        [self openAddressInNewTab:address];
}

- (void)skipWelcome
{
    if (!_welcomeNeeded)
        return;
    _welcomeNeeded = NO;
    [MHWelcomeView finish];
    [_welcomeView removeFromSuperview];
    [_welcomeView release];
    _welcomeView = nil;
}

- (void)finishWelcome
{
    UIView* welcome = [[_welcomeView retain] autorelease];
    [self skipWelcome];
    welcome.userInteractionEnabled = NO;
    [self.view addSubview:welcome];
    [UIView animateWithDuration:kLayoutDuration animations:^{ welcome.alpha = 0; } completion:^(BOOL finished) { [welcome removeFromSuperview]; }];
}

- (void)openAddressInNewTab:(NSString*)address
{
    [self skipWelcome];
    if ([_session.tabList.selectedTab.history count])
        [_session openAddress:address inBackground:NO];
    else
        [self openAddress:address];
}

- (void)showTabs
{
    if (_tabsPanel)
        return;
    [_addressField resignFirstResponder];
    [self captureSnapshot];
    _tabsPanel = [[MHTabsPanel alloc] initWithTabList:_session.tabList delegate:self];
    _tabsPanel.topInset = [self topInset];
    [self presentPanel:_tabsPanel];
    [_tabsPanel revealSelectedTab];
}

- (void)tabOverview:(MHTabOverviewView*)tabOverview didSelectTab:(MHTab*)tab
{
    [_session selectTab:tab];
    [self closePanel];
}

- (void)tabOverview:(MHTabOverviewView*)tabOverview didCloseTab:(MHTab*)tab
{
    [_session closeTab:tab];
    [self openHomeIfBlank];
}

- (UIImage*)tabOverview:(MHTabOverviewView*)tabOverview snapshotOfTab:(MHTab*)tab
{
    return [_snapshotStore snapshotOfTab:tab];
}

- (void)tabsPanelDidRequestNewTab:(MHTabsPanel*)panel
{
    [self closePanel];
    [self openNewTab];
}

- (void)tabsPanelDidRequestClosingAllTabs:(MHTabsPanel*)panel
{
    [self confirm:NSLocalizedString(@"Close all tabs?", nil) message:nil button:NSLocalizedString(@"Close all", nil) action:@selector(closeAllTabs)];
}

- (void)tabsPanelDidFinish:(MHTabsPanel*)panel
{
    [self closePanel];
}

- (void)closeAllTabs
{
    [_session closeAllTabs];
    [self openHomeIfBlank];
    [self closePanel];
}

- (void)startView:(MHStartView*)startView didSelectBookmark:(MHVisit*)bookmark
{
    [self openAddress:bookmark.address];
}

- (void)startView:(MHStartView*)startView didSelectFrequentSite:(MHVisit*)site
{
    [self openAddress:site.address];
}

- (void)startView:(MHStartView*)startView didPressFrequentSite:(MHVisit*)site inTile:(UIView*)tile
{
    MHMenuItem* remove = [MHMenuItem itemWithTitle:NSLocalizedString(@"Remove", nil) detail:site.title action:@selector(hideFrequentSite:) value:site.address];
    [self showMenuItems:[NSArray arrayWithObject:remove] anchor:[self.view convertRect:tile.bounds fromView:tile]];
}

- (void)hideFrequentSite:(NSString*)address
{
    [_visitStore hideFrequentSiteOfAddress:address];
    [self updateStartView];
}

- (void)startView:(MHStartView*)startView didSelectClosedTab:(MHTab*)tab
{
    [_session reopenClosedTab:[[tab retain] autorelease]];
}

- (void)presentPanel:(UIView*)panel
{
    const CGRect bounds = self.view.bounds;
    panel.frame = CGRectOffset(bounds, 0, bounds.size.height);
    [self.view addSubview:panel];
    [panel layoutIfNeeded];
    [UIView animateWithDuration:kLayoutDuration animations:^{ panel.frame = bounds; }];
}

- (void)closePanel
{
    UIView* panel = _tabsPanel ? _tabsPanel : _panel;
    if (!panel)
        return;
    _tabsPanel = nil;
    _panel = nil;
    _panelList.delegate = nil;
    [_panelList release];
    _panelList = nil;
    _settingsView.target = nil;
    [_settingsView release];
    _settingsView = nil;
    panel.userInteractionEnabled = NO;
    [self updateStartView];
    [UIView animateWithDuration:kLayoutDuration animations:^{ panel.frame = CGRectOffset(panel.frame, 0, panel.frame.size.height); }
                     completion:^(BOOL finished) { [panel removeFromSuperview]; }];
    [panel release];
}

- (void)showPanelWithTitle:(NSString*)title emptyText:(NSString*)emptyText entries:(NSArray*)entries
{
    if (_panel || _tabsPanel)
        return;
    _panelList = [[MHEntryListView alloc] initWithFrame:CGRectZero emptyText:emptyText];
    _panelList.delegate = self;
    [_panelList setEntries:entries];
    [_addressField resignFirstResponder];
    [_findBar endEditing:YES];
    MHPanelView* panel = [[MHPanelView alloc] initWithTitle:title contentView:_panelList target:self doneAction:@selector(closePanel)];
    panel.topInset = [self topInset];
    _panel = panel;
    [self presentPanel:_panel];
}

- (void)showBookmarks
{
    [self showPanelWithTitle:NSLocalizedString(@"Bookmarks", nil) emptyText:NSLocalizedString(@"No bookmarks yet.", nil) entries:listEntriesWithIcons([_visitStore bookmarks])];
    _panel.tag = kBookmarksPanel;
}

- (void)showHistory
{
    [self showPanelWithTitle:NSLocalizedString(@"History", nil) emptyText:NSLocalizedString(@"The history is empty.", nil)
        entries:listEntriesWithIcons([_visitStore recentVisitsBefore:CGFLOAT_MAX limit:kMaximumShownVisits])];
    _panel.tag = kHistoryPanel;
}

- (NSArray*)downloadEntries
{
    NSArray* downloads = [_downloads allDownloads];
    NSMutableArray* entries = [NSMutableArray arrayWithCapacity:[downloads count]];
    for (MHDownload* download in downloads)
        [entries addObject:[MHListEntry entryWithTitle:download.name detail:[download statusText] value:download]];
    return entries;
}

- (void)showDownloads
{
    [self showPanelWithTitle:NSLocalizedString(@"Downloads", nil) emptyText:NSLocalizedString(@"No downloads yet. Tap a file on a page or hold a finger on a link.", nil) entries:[self downloadEntries]];
    _panel.tag = kDownloadsPanel;
}

- (void)downloadsDidChange:(MHDownloads*)downloads
{
    if (_panel.tag == kDownloadsPanel)
        [_panelList setEntries:[self downloadEntries]];
}

- (void)openFileAtPath:(NSString*)path
{
    _fileViewer.delegate = nil;
    [_fileViewer release];
    _fileViewer = [[UIDocumentInteractionController interactionControllerWithURL:[NSURL fileURLWithPath:path]] retain];
    _fileViewer.delegate = self;
    if (![_fileViewer presentPreviewAnimated:YES] && ![_fileViewer presentOptionsMenuFromRect:CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1) inView:self.view animated:YES])
        [self showNotice:NSLocalizedString(@"There is no app to open this file", nil)];
}

- (UIViewController*)documentInteractionControllerViewControllerForPreview:(UIDocumentInteractionController*)controller
{
    return self;
}

- (void)downloadPressedLink
{
    MHTab* tab = _session.tabList.selectedTab;
    [_downloads downloadAddress:_pressedLink referrer:_committedAddress tab:tab.engineTab kept:!tab.confidential];
    [self showDownloads];
}

- (BOOL)entryList:(MHEntryListView*)entryList canRemoveEntry:(MHListEntry*)entry
{
    return entryList == _panelList && ([entry.value isKindOfClass:[MHVisit class]] || [entry.value isKindOfClass:[MHDownload class]]);
}

- (void)entryList:(MHEntryListView*)entryList didRequestRemovalOfEntry:(MHListEntry*)entry
{
    if (_panel.tag == kDownloadsPanel) {
        [self requestRemovalOfDownload:entry.value];
        return;
    }
    [entryList removeEntry:entry];
    MHVisit* visit = entry.value;
    if (_panel.tag == kBookmarksPanel) {
        [_visitStore removeBookmarkWithAddress:visit.address];
        [self updateBookmarkMark];
    } else {
        [_visitStore removeVisitToAddress:visit.address];
    }
}

- (void)requestRemovalOfDownload:(MHDownload*)download
{
    if (_confirmation)
        return;
    [_removedDownload release];
    _removedDownload = [download retain];
    [self confirm:NSLocalizedString(download.finished ? @"Delete the file?" : @"Remove the download?", nil) message:[download name] button:NSLocalizedString(@"Delete", nil) action:@selector(removeRequestedDownload)];
}

- (void)removeRequestedDownload
{
    [_downloads removeDownload:_removedDownload];
    [_removedDownload release];
    _removedDownload = nil;
}

- (void)entryList:(MHEntryListView*)entryList didSelectEntry:(MHListEntry*)entry
{
    id value = entry.value;
    if ([value isKindOfClass:[MHDownload class]]) {
        MHDownload* download = value;
        if (download.finished)
            [self openFileAtPath:download.path];
        else
            [_downloads retryDownload:download];
    } else {
        [_addressField resignFirstResponder];
        [self closePanel];
        if ([value isKindOfClass:[MHTab class]])
            [_session selectTab:value];
        else
            [self openAddress:[value isKindOfClass:[MHVisit class]] ? [value address] : value];
    }
}

- (void)clearHistory
{
    [_visitStore removeVisitsSince:0];
    [_session forgetClosedTabs];
    [[MHSiteIconStore sharedStore] removeIconsExceptOfAddresses:[[_visitStore bookmarks] valueForKey:@"address"]];
    [_snapshotStore removeSnapshotsExceptInTabList:_session.tabList];
}

- (void)clearSiteData
{
    if (_started)
        _host->clearSiteData();
}

- (void)confirm:(NSString*)question message:(NSString*)message button:(NSString*)button action:(SEL)action
{
    [self confirm:question message:message button:button input:nil action:action];
}

- (void)confirm:(NSString*)question message:(NSString*)message button:(NSString*)button input:(NSString*)input action:(SEL)action
{
    if (_confirmation)
        return;
    _confirmedAction = action;
    _confirmation = [[MHDialogView alloc] initWithTitle:question message:message cancelTitle:NSLocalizedString(@"Cancel", nil) acceptTitle:button input:input];
    _confirmation.delegate = self;
    [self presentDialog:_confirmation];
}

- (void)presentDialog:(MHDialogView*)dialog
{
    [_addressField resignFirstResponder];
    [_findBar endEditing:YES];
    dialog.keyboardTop = _keyboardTop;
    [dialog presentInView:self.view];
}

- (NSString*)defaultDialogCancelTitle
{
    return NSLocalizedString(@"Cancel", nil);
}

- (void)presentDialogWithTitle:(NSString*)title message:(NSString*)message cancelTitle:(NSString*)cancelTitle acceptTitle:(NSString*)acceptTitle input:(NSString*)input
{
    _pageDialog = [[MHDialogView alloc] initWithTitle:title message:message cancelTitle:cancelTitle acceptTitle:acceptTitle input:input];
    _pageDialog.delegate = self;
    [self presentDialog:_pageDialog];
}

- (NSString*)questionForPermission:(mh::device::PermissionTopic)topic
{
    NSString* question = [super questionForPermission:topic];
    return NSLocalizedString(question, nil);
}

- (NSString*)allowTitle
{
    return NSLocalizedString(@"Allow", nil);
}

- (NSString*)refuseTitle
{
    return NSLocalizedString(@"Don’t Allow", nil);
}

- (void)dismissDialog
{
    _pageDialog.delegate = nil;
    [_pageDialog finishAccepted:NO];
    [_pageDialog release];
    _pageDialog = nil;
}

- (void)dialogView:(MHDialogView*)dialogView didFinishAccepted:(BOOL)accepted
{
    dialogView.delegate = nil;
    [dialogView autorelease];
    if (dialogView == _updateDialog) {
        [self finishUpdateDialogAccepted:accepted];
        return;
    }
    if (dialogView == _pageDialog) {
        _pageDialog = nil;
        [self finishDialogAccepted:accepted input:[dialogView input]];
        return;
    }
    _confirmation = nil;
    if (accepted) {
        [self performSelector:_confirmedAction withObject:[dialogView input] afterDelay:0];
    } else if (_offeredDownload) {
        [_downloads declineDownload:_offeredDownload];
        [_offeredDownload release];
        _offeredDownload = nil;
    }
}

- (void)offerDownload:(const mh::app::HostMessage&)message
{
    MHDownload* download = [_downloads downloadFromMessage:message];
    if (_confirmation || _offeredDownload) {
        [_downloads declineDownload:download];
        return;
    }
    _offeredDownload = [download retain];
    [self confirm:NSLocalizedString(@"Download the file?", nil) message:[download descriptionText] button:NSLocalizedString(@"Download", nil) action:@selector(acceptOfferedDownload)];
}

- (void)acceptOfferedDownload
{
    [_downloads acceptDownload:_offeredDownload];
    [_offeredDownload release];
    _offeredDownload = nil;
    [self showDownloads];
}

- (void)showNotice:(NSString*)text
{
    MHDialogView* notice = [[MHDialogView alloc] initWithTitle:text message:nil cancelTitle:nil acceptTitle:NSLocalizedString(@"OK", nil) input:nil];
    [self presentDialog:notice];
    [notice release];
}

- (void)showMenuItems:(NSArray*)items anchor:(CGRect)anchor
{
    [self showMenuItems:items title:nil anchor:anchor];
}

- (void)showMenuItems:(NSArray*)items title:(NSString*)title anchor:(CGRect)anchor
{
    MHMenuView* menu = [[MHMenuView alloc] initWithItems:items title:title target:self];
    [menu presentInView:self.view anchor:anchor];
    [_menuView release];
    _menuView = menu;
}

- (void)showMenu
{
    [_addressField resignFirstResponder];
    if (_menuWaits)
        return;
    _readerOffered = NO;
    if (!_started || !_hasContent || _readerBar) {
        [self presentMenu];
        return;
    }
    _menuWaits = YES;
    _articleRequest = _host->findArticle();
    [self performSelector:@selector(presentMenu) withObject:nil afterDelay:kArticleDelay];
}

- (void)showArticle:(const mh::app::HostMessage&)message
{
    _articleRequest = 0;
    if (_menuWaits) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(presentMenu) object:nil];
        _readerOffered = message.hasArticle;
        [self presentMenu];
    } else if (message.hasArticle && _menuView.superview && _menuView.userInteractionEnabled) {
        [_menuView addItem:[self readerItem]];
    }
}

- (MHMenuItem*)readerItem
{
    return [MHMenuItem itemWithTitle:NSLocalizedString(@"Reader view", nil) detail:_readerBar ? NSLocalizedString(@"On", nil) : nil action:@selector(toggleReader)];
}

- (void)toggleReader
{
    if (_readerBar)
        _host->hideReader();
    else
        _host->showReader([MHReaderBar savedStyle]);
}

- (void)setReaderShown:(BOOL)shown
{
    if (shown)
        _backButton.enabled = YES;
    if (shown == (_readerBar != nil))
        return;
    [self closeFindBar];
    if (!shown) {
        _readerBar.delegate = nil;
        [_readerBar removeFromSuperview];
        [_readerBar release];
        _readerBar = nil;
        return;
    }
    _readerBar = [[MHReaderBar alloc] initWithFrame:CGRectZero];
    _readerBar.delegate = self;
    [_topBar addSubview:_readerBar];
    [_topBar bringSubviewToFront:_barSeparator];
    [_topBar bringSubviewToFront:_loadingLine];
    [self layoutChrome];
}

- (void)readerBar:(MHReaderBar*)readerBar didChooseStyle:(mh::page::ReaderStyle)style
{
    _host->showReader(style);
}

- (void)readerBarDidFinish:(MHReaderBar*)readerBar
{
    _host->hideReader();
}

- (void)goBack:(id)sender
{
    if (_readerBar)
        _host->hideReader();
    else
        [super goBack:sender];
}

- (void)presentMenu
{
    _menuWaits = NO;
    NSString* address = [self currentAddress];
    NSMutableArray* items = [NSMutableArray array];
    if (_readerOffered || _readerBar)
        [items addObject:[self readerItem]];
    MHTab* tab = _session.tabList.selectedTab;
    if (isTablet() || tab.confidential)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"New tab", nil) detail:nil action:@selector(openOrdinaryTab)]];
    if (!tab.confidential)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"New private tab", nil) detail:nil action:@selector(openPrivateTab)]];
    if (address && !isTablet()) {
        NSString* title = [_visitStore isBookmarked:address] ? NSLocalizedString(@"Remove bookmark", nil) : NSLocalizedString(@"Add bookmark", nil);
        [items addObject:[MHMenuItem itemWithTitle:title detail:nil action:@selector(toggleBookmark)]];
    }
    if (address)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Copy or send link", nil) detail:nil action:@selector(shareAddress)]];
    if (_hasContent)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Find on page", nil) detail:nil action:@selector(showFindBar)]];
    if (address)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Desktop version", nil)
            detail:[_desktopSites wantsDesktopOnAddress:address confidential:tab.confidential] ? NSLocalizedString(@"On", nil) : NSLocalizedString(@"Off", nil) action:@selector(toggleDesktop)]];
    [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Bookmarks", nil) detail:nil action:@selector(showBookmarks)]];
    [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"History", nil) detail:nil action:@selector(showHistory)]];
    const NSUInteger downloading = [_downloads activeCount];
    [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Downloads", nil)
        detail:downloading ? [NSString stringWithFormat:NSLocalizedString(@"in progress: %lu", nil), static_cast<unsigned long>(downloading)] : nil action:@selector(showDownloads)]];
    if (isTablet() && [_session.tabList.closedTabs count])
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Reopen closed tab", nil) detail:nil action:@selector(reopenLastClosedTab)]];
    if (address && _contentBlocker.enabled)
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Ad blocking", nil)
            detail:[_contentBlocker blocksOnAddress:address] ? NSLocalizedString(@"On", nil) : NSLocalizedString(@"Off", nil) action:@selector(toggleAdBlocking)]];
    [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Settings", nil) detail:nil action:@selector(showSettings)]];
    [self showMenuItems:items anchor:[self.view convertRect:_menuButton.bounds fromView:_menuButton]];
}

- (void)toggleBookmark
{
    NSString* address = [self currentAddress];
    if (!address)
        return;
    if ([_visitStore isBookmarked:address])
        [_visitStore removeBookmarkWithAddress:address];
    else
        [_visitStore addBookmarkWithAddress:address title:[_session.tabList.selectedTab displayTitle]];
    [self updateBookmarkMark];
}

- (void)toggleAdBlocking
{
    NSString* address = [self currentAddress];
    if (!address)
        return;
    [_contentBlocker setBlocks:![_contentBlocker blocksOnAddress:address] onAddress:address];
    [self reload:nil];
}

- (void)showFindBar
{
    [self showBarsAtOnce];
    if (!_findBar) {
        _findBar = [[MHFindBar alloc] initWithFrame:CGRectZero];
        _findBar.delegate = self;
        [_topBar addSubview:_findBar];
        _findDocument = _documentId;
        [self layoutChrome];
    }
    [_findBar beginEditing];
}

- (void)closeFindBar
{
    if (!_findBar)
        return;
    [_findBar endEditing:YES];
    _findBar.delegate = nil;
    [_findBar removeFromSuperview];
    [_findBar release];
    _findBar = nil;
    if (_started)
        _host->resetFind();
}

- (void)findBar:(MHFindBar*)findBar didRequestText:(NSString*)text forward:(BOOL)forward
{
    if (_started)
        _findRequest = _host->findText(mh::StringView::fromCString([text UTF8String]), forward);
}

- (void)findBarDidClearText:(MHFindBar*)findBar
{
    _findRequest = 0;
    if (_started)
        _host->resetFind();
}

- (void)findBarDidFinish:(MHFindBar*)findBar
{
    [self closeFindBar];
}

- (void)showFound:(const mh::app::HostMessage&)message
{
    const mh::page::FindResult& found = message.found;
    [_findBar showMatch:found.index ofCount:found.count];
    if (!found.count || message.scrollDocumentId != _documentId || !_hasContent)
        return;
    const CGFloat scale = _pageScale * _scrollView.zoomScale;
    const CGRect match = CGRectMake(found.rect.x * scale, found.rect.y * scale, found.rect.width * scale, found.rect.height * scale);
    CGRect visible = _scrollView.bounds;
    visible.size.height -= _scrollView.contentInset.bottom;
    if (CGRectContainsRect(visible, match))
        return;
    CGPoint offset = visible.origin;
    if (CGRectGetMinX(match) < CGRectGetMinX(visible) || CGRectGetMaxX(match) > CGRectGetMaxX(visible))
        offset.x = CGRectGetMinX(match) - kFoundSideInset;
    if (CGRectGetMinY(match) < CGRectGetMinY(visible) || CGRectGetMaxY(match) > CGRectGetMaxY(visible))
        offset.y = CGRectGetMidY(match) - visible.size.height / 2;
    const CGSize content = _scrollView.contentSize;
    offset.x = MAX(0, MIN(offset.x, content.width - visible.size.width));
    offset.y = MAX(0, MIN(offset.y, content.height - visible.size.height));
    [_scrollView setContentOffset:offset animated:NO];
}

- (void)reopenLastClosedTab
{
    NSArray* closed = _session.tabList.closedTabs;
    if ([closed count])
        [_session reopenClosedTab:[[[closed objectAtIndex:0] retain] autorelease]];
}

- (void)shareAddress
{
    NSString* address = [self currentAddress];
    if (!address)
        return;
    Class activityClass = NSClassFromString(@"UIActivityViewController");
    if (!activityClass) {
        NSMutableArray* items = [NSMutableArray array];
        if (clipboardAvailable())
            [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Copy link", nil) detail:nil action:@selector(copyAddress)]];
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Send by mail", nil) detail:nil action:@selector(mailAddress)]];
        [self showMenuItems:items anchor:[self.view convertRect:_menuButton.bounds fromView:_menuButton]];
        return;
    }
    UIViewController* activity = [[[activityClass alloc] initWithActivityItems:[NSArray arrayWithObject:[NSURL URLWithString:address]] applicationActivities:nil] autorelease];
    if (!isTablet()) {
        [self presentViewController:activity animated:YES completion:nil];
        return;
    }
    [_sharePopover dismissPopoverAnimated:NO];
    [_sharePopover release];
    _sharePopover = [[UIPopoverController alloc] initWithContentViewController:activity];
    [_sharePopover presentPopoverFromRect:_menuButton.bounds inView:_menuButton permittedArrowDirections:UIPopoverArrowDirectionAny animated:YES];
}

- (NSArray*)downloadedFiles
{
    NSMutableArray* files = [NSMutableArray array];
    for (MHDownload* download in [_downloads allDownloads]) {
        if (download.finished && !download.failed && [[NSFileManager defaultManager] fileExistsAtPath:download.path])
            [files addObject:[MHPickedFile fileWithPath:download.path name:download.name]];
    }
    return files;
}

- (void)copyAddress
{
    [UIPasteboard generalPasteboard].string = [self currentAddress];
}

- (void)mailAddress
{
    CFStringRef escaped = CFURLCreateStringByAddingPercentEscapes(kCFAllocatorDefault, (CFStringRef)[self currentAddress], NULL, CFSTR("!*'();:@&=+$,/?#[]"), kCFStringEncodingUTF8);
    if (!escaped)
        return;
    NSURL* mail = [NSURL URLWithString:[@"mailto:?body=" stringByAppendingString:(NSString*)escaped]];
    CFRelease(escaped);
    [[UIApplication sharedApplication] openURL:mail];
}

- (void)textFieldDidBeginEditing:(UITextField*)field
{
    if (field != _addressField)
        return;
    _addressEditing = YES;
    if ([_committedAddress length])
        field.text = _committedAddress;
    field.textAlignment = NSTextAlignmentLeft;
    [self colorPlaceholder];
    [self layoutChromeAnimated];
    [self performSelector:@selector(selectAddress) withObject:nil afterDelay:0];
}

- (void)textFieldDidEndEditing:(UITextField*)field
{
    [super textFieldDidEndEditing:field];
    if (field != _addressField)
        return;
    _addressEditing = NO;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateSuggestions) object:nil];
    _suggestionList.hidden = YES;
    field.textAlignment = NSTextAlignmentCenter;
    [self colorPlaceholder];
    [self showCommittedAddress];
    [self layoutChromeAnimated];
}

- (void)showCommittedAddress
{
    _addressField.text = displayedAddress(_committedAddress);
}

- (void)selectAddress
{
    if ([_addressField isFirstResponder] && [_addressField.text length])
        selectWholeText(_addressField);
}

- (void)cancelEditing
{
    [_addressField resignFirstResponder];
}

- (void)addressChanged
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(updateSuggestions) object:nil];
    [self performSelector:@selector(updateSuggestions) withObject:nil afterDelay:kSuggestionDelay];
}

- (void)updateSuggestions
{
    NSString* text = [_addressField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    _suggestionList.hidden = !_addressEditing || ![text length];
    if (_suggestionList.hidden)
        return;
    NSMutableArray* entries = [NSMutableArray array];
    if ([MHSearchEngine isAddress:text])
        [entries addObject:[MHListEntry entryWithTitle:text detail:NSLocalizedString(@"Open address", nil) value:text]];
    NSString* search = [[MHSearchEngine selectedEngine] addressForQuery:text];
    if (search)
        [entries addObject:[MHListEntry entryWithTitle:text detail:[NSString stringWithFormat:NSLocalizedString(@"Search with %@", nil), [MHSearchEngine selectedEngine].name] value:search]];
    NSUInteger shownTabs = 0;
    for (MHTab* tab in _session.tabList.tabs) {
        if (shownTabs == kMaximumTabSuggestions)
            break;
        MHHistoryEntry* current = [tab currentEntry];
        if (tab == _session.tabList.selectedTab || !(containsText(current.title, text) || containsText(current.address, text)))
            continue;
        [entries addObject:[MHListEntry entryWithTitle:[tab displayTitle] detail:NSLocalizedString(@"Switch to open tab", nil) value:tab]];
        ++shownTabs;
    }
    [entries addObjectsFromArray:listEntries([_visitStore entriesMatching:text limit:kMaximumSuggestions])];
    [_suggestionList setEntries:entries];
}

- (void)keyboardChanged:(NSNotification*)notification
{
    [self showBarsAtOnce];
    [super keyboardChanged:notification];
    const CGRect keyboard = keyboardFrame(notification);
    _keyboardTop = [[notification name] isEqualToString:UIKeyboardWillHideNotification] ? CGFLOAT_MAX : CGRectGetMinY([self.view convertRect:keyboard fromView:nil]);
    _confirmation.keyboardTop = _keyboardTop;
    _pageDialog.keyboardTop = _keyboardTop;
    _updateDialog.keyboardTop = _keyboardTop;
    [self layoutChrome];
}

- (UIToolbar*)createInputToolbar
{
    UIToolbar* toolbar = [super createInputToolbar];
    toolbar.barStyle = lightAppearance() ? UIBarStyleDefault : UIBarStyleBlack;
    const BOOL flat = [toolbar respondsToSelector:@selector(setBarTintColor:)];
    if (!flat && lightAppearance())
        toolbar.tintColor = raisedColor();
    for (UIBarButtonItem* item in toolbar.items) {
        if ([item respondsToSelector:@selector(setTintColor:)])
            item.tintColor = flat ? textColor() : [UIColor colorWithWhite:lightAppearance() ? kLightToolbarItemWhite : kToolbarItemWhite alpha:1];
    }
    return toolbar;
}

- (UIReturnKeyType)returnKeyForInputType:(NSString*)type
{
    return UIReturnKeyDefault;
}

- (void)pageView:(MHPageView*)pageView touches:(const MHPageTouch*)contacts count:(NSUInteger)count phase:(MHPageTouchPhase)phase
{
    if (_fullscreen && phase == MHPageTouchStart)
        [self showFullscreenExit];
    if (phase == MHPageTouchStart) {
        const BOOL alone = !_pressing && count == 1;
        if (_pressedText) {
            replaceString(_pressedText, nil);
            if (_started)
                _host->clearSelection();
        }
        [self cancelPress];
        _pressTaken = NO;
        if (alone) {
            _pressing = YES;
            _pressedTouch = contacts[0];
            [self performSelector:@selector(pressLasted) withObject:nil afterDelay:kPressDuration inModes:[NSArray arrayWithObject:NSRunLoopCommonModes]];
        }
    } else if (_pressTaken) {
        return;
    } else if (_pressing) {
        const CGFloat x = contacts[0].screen.x - _pressedTouch.screen.x;
        const CGFloat y = contacts[0].screen.y - _pressedTouch.screen.y;
        if (phase != MHPageTouchMove || count > 1 || x * x + y * y > kPressTolerance * kPressTolerance)
            [self cancelPress];
    }
    [super pageView:pageView touches:contacts count:count phase:phase];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer*)recognizer shouldReceiveTouch:(UITouch*)touch
{
    if (recognizer != _edgeSwipe)
        return YES;
    for (UIView* page in [NSArray arrayWithObjects:_scrollView, _fixedViewport, _coverView, _errorView, _startView, nil]) {
        if ([touch.view isDescendantOfView:page])
            return YES;
    }
    return NO;
}

- (BOOL)edgeSwipe:(MHEdgeSwipeRecognizer*)edgeSwipe canStartFromLeft:(BOOL)fromLeft
{
    return !_fullscreen && !_addressEditing && !_panContacts && (fromLeft ? _backButton : _forwardButton).enabled;
}

- (MHEdgeSwipeDecision)edgeSwipeDecision:(MHEdgeSwipeRecognizer*)edgeSwipe
{
    if (!_hasContent || !_errorView.hidden || !_startView.hidden)
        return MHEdgeSwipeAccepted;
    if (![self edgeSwipeStaysAllowed:edgeSwipe] || _pressTaken || _pagePinching || _scrollView.zooming || _scrollView.zoomBouncing)
        return MHEdgeSwipeRefused;
    const CGFloat scale = _pageScale * _scrollView.zoomScale;
    const CGPoint offset = _scrollView.contentOffset;
    CGPoint minimum, maximum;
    [self pageOffsetFrom:&minimum to:&maximum];
    const CGPoint start = edgeSwipe.startPoint;
    const CGPoint current = edgeSwipe.currentPoint;
    const mh::page::TouchQuery query = { static_cast<float>(_panClient.x), static_cast<float>(_panClient.y),
        static_cast<float>((start.x - current.x) / scale), static_cast<float>((start.y - current.y) / scale),
        static_cast<float>(offset.x / scale), static_cast<float>(offset.y / scale),
        static_cast<float>(MIN(minimum.x, offset.x) / scale), static_cast<float>(MIN(minimum.y, offset.y) / scale),
        static_cast<float>(maximum.x / scale), static_cast<float>(maximum.y / scale) };
    const mh::page::TouchDecision decision = _layerTree->decidePan(query);
    if (!decision.refusal || strcmp(decision.refusal, "edge") || strcmp(decision.label, "viewport"))
        return MHEdgeSwipeRefused;
    return decision.contested ? MHEdgeSwipeUndecided : MHEdgeSwipeAccepted;
}

- (BOOL)edgeSwipeStaysAllowed:(MHEdgeSwipeRecognizer*)edgeSwipe
{
    return !_panPrevented && !_panScrolling;
}

- (void)edgeSwiped
{
    const BOOL released = _edgeSwipe.state == UIGestureRecognizerStateEnded;
    if (_edgeSwipe.state == UIGestureRecognizerStateBegan && !_edgeArrow) {
        _edgeArrow = [[MHEdgeArrowView alloc] initFromLeft:_edgeSwipe.fromLeft];
        [self.view addSubview:_edgeArrow];
    }
    if (_edgeSwipe.state == UIGestureRecognizerStateCancelled) {
        [self hideEdgeArrow];
        return;
    }
    [_edgeArrow showDistance:[_edgeSwipe distance] atHeight:_edgeSwipe.startPoint.y];
    if (!released)
        return;
    const BOOL ready = _edgeArrow.ready;
    [self hideEdgeArrow];
    if (!ready)
        return;
    if (_edgeSwipe.fromLeft)
        [self goBack:_backButton];
    else
        [self goForward:_forwardButton];
}

- (void)hideEdgeArrow
{
    [_edgeArrow hide];
    [_edgeArrow release];
    _edgeArrow = nil;
}

- (void)cancelPress
{
    _pressing = NO;
    _targetRequest = 0;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(pressLasted) object:nil];
}

- (void)pressLasted
{
    if (_started && _pressing && _hasContent && _pageScale > 0)
        _targetRequest = _host->requestTarget(static_cast<float>(_pressedTouch.page.x / _pageScale), static_cast<float>(_pressedTouch.page.y / _pageScale), _documentId);
}

- (void)showPressed:(const mh::app::HostMessage&)message
{
    if (message.text.isEmpty())
        [self showPressedTarget:message.target];
    else
        [self showPressedText:message];
}

- (void)takePress
{
    [self cancelPress];
    _pressTaken = YES;
    _pressedTouch.timestamp = 0;
    [super pageView:_pageView touches:&_pressedTouch count:1 phase:MHPageTouchCancel];
}

- (void)showPressedText:(const mh::app::HostMessage&)message
{
    [self takePress];
    replaceString(_pressedText, stringFromText(message.text));
    const CGPoint point = [self.view convertPoint:_pressedTouch.page fromView:_pageView];
    if (!clipboardAvailable())
        return;
    MHMenuItem* copy = [MHMenuItem itemWithTitle:NSLocalizedString(@"Copy", nil) detail:nil action:@selector(copyPressedText)];
    [self showMenuItems:[NSArray arrayWithObject:copy] anchor:CGRectMake(point.x, point.y, 1, 1)];
}

- (void)copyPressedText
{
    [UIPasteboard generalPasteboard].string = _pressedText;
}

- (void)showPressedTarget:(const mh::page::PageTarget&)target
{
    [self cancelPress];
    NSString* link = target.link.isValid() ? stringFromUrl(target.link) : nil;
    NSString* image = target.image.isValid() ? stringFromUrl(target.image) : nil;
    replaceString(_pressedLink, isWebAddress(link) ? link : nil);
    replaceString(_pressedImage, isWebAddress(image) ? image : nil);
    if (!_pressedLink && !_pressedImage)
        return;
    [self takePress];
    NSMutableArray* items = [NSMutableArray array];
    if (_pressedLink) {
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Open in new tab", nil) detail:nil action:@selector(openPressedLink)]];
        if (clipboardAvailable())
            [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Copy link", nil) detail:nil action:@selector(copyPressedLink)]];
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Download file", nil) detail:nil action:@selector(downloadPressedLink)]];
    }
    if (_pressedImage) {
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Open image", nil) detail:nil action:@selector(openPressedImage)]];
        [items addObject:[MHMenuItem itemWithTitle:NSLocalizedString(@"Save image", nil) detail:nil action:@selector(savePressedImage)]];
    }
    const CGPoint point = [self.view convertPoint:_pressedTouch.page fromView:_pageView];
    [self showMenuItems:items anchor:CGRectMake(point.x, point.y, 1, 1)];
}

- (void)openPressedLink
{
    [_session openAddress:_pressedLink inBackground:YES];
}

- (void)copyPressedLink
{
    [UIPasteboard generalPasteboard].string = _pressedLink;
}

- (void)openPressedImage
{
    [_session openAddress:_pressedImage inBackground:NO];
}

- (void)savePressedImage
{
    if (_started)
        _host->fetchImage(mh::StringView::fromCString([_pressedImage UTF8String]));
}

- (void)saveImageData:(const mh::Vector<mh::u8>&)data
{
    UIImage* image = data.isEmpty() ? nil : [UIImage imageWithData:[NSData dataWithBytes:data.data() length:data.size()]];
    if (image)
        UIImageWriteToSavedPhotosAlbum(image, self, @selector(image:didFinishSavingWithError:contextInfo:), nullptr);
    else
        [self showNotice:NSLocalizedString(@"The image could not be saved", nil)];
}

- (void)image:(UIImage*)image didFinishSavingWithError:(NSError*)error contextInfo:(void*)context
{
    [self showNotice:error ? NSLocalizedString(@"The image could not be saved", nil) : NSLocalizedString(@"The image is saved to Photos", nil)];
}

- (void)didReceiveMemoryWarning
{
    [_session unloadBackgroundTabs];
    [super didReceiveMemoryWarning];
}

- (void)applicationDidEnterBackground:(NSNotification*)notification
{
    [super applicationDidEnterBackground:notification];
    [MHRunningMark remove];
    [self captureSnapshot];
    if (_session.tabList.selectedTab.confidential && !_privacyCover) {
        _privacyCover = [[UIView alloc] initWithFrame:self.view.bounds];
        _privacyCover.backgroundColor = baseColor();
        _privacyCover.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.view addSubview:_privacyCover];
    }
    [_session save];
    [[NSUserDefaults standardUserDefaults] synchronize];
    UIApplication* application = [UIApplication sharedApplication];
    [self finishSavingTask];
    _savingTask = [application beginBackgroundTaskWithExpirationHandler:^{ [self finishSavingTask]; }];
    [self performSelector:@selector(finishSavingTaskWhenIdle) withObject:nil afterDelay:kSavingTaskDuration];
}

- (void)applicationWillEnterForeground:(NSNotification*)notification
{
    [MHRunningMark place];
    [super applicationWillEnterForeground:notification];
    [_privacyCover removeFromSuperview];
    [_privacyCover release];
    _privacyCover = nil;
    [self checkForUpdateIfNeeded];
}

- (void)finishSavingTaskWhenIdle
{
    if ([_downloads activeCount])
        [self performSelector:@selector(finishSavingTaskWhenIdle) withObject:nil afterDelay:kSavingTaskDuration];
    else
        [self finishSavingTask];
}

- (void)finishSavingTask
{
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(finishSavingTaskWhenIdle) object:nil];
    if (_savingTask == UIBackgroundTaskInvalid)
        return;
    [[UIApplication sharedApplication] endBackgroundTask:_savingTask];
    _savingTask = UIBackgroundTaskInvalid;
}

- (void)shutdown
{
    if (!_started)
        return;
    [super shutdown];
    mh::Vector<mh::app::HostMessage> messages;
    _host->takeMessages(messages);
    for (mh::app::HostMessage& message : messages) {
        if (message.type == mh::app::MessageType::Tile)
            mh::app::EngineHost::releaseTile(message.tile);
        else if (message.type == mh::app::MessageType::TabUpdated)
            [_session applyMessage:message];
    }
    [_session saveAndWait];
}

@end
