#import "MHMinimalBrowserController+Settings.h"
#import "MHMinimalBrowserController+Updates.h"

#import "MHAppearance.h"
#import "MHContentBlocker.h"
#import "MHDesktopSites.h"
#import "MHLanguage.h"
#import "MHMenuView.h"
#import "MHPanelView.h"
#import "MHPreferences.h"
#import "MHSearchEngine.h"
#import "MHSettingsView.h"
#import "MHTab.h"
#import "MHTabList.h"

using namespace mh::browser;

namespace {

mh::StringView viewOf(NSString* text)
{
    return mh::StringView::fromCString([text UTF8String]);
}

NSString* zoomText(NSInteger percent)
{
    return [NSString stringWithFormat:@"%ld %%", static_cast<long>(percent)];
}

NSString* versionText()
{
    NSBundle* bundle = [NSBundle mainBundle];
    return [NSString stringWithFormat:NSLocalizedString(@"Version %@, build %@", nil), [bundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"], [bundle objectForInfoDictionaryKey:@"CFBundleVersion"]];
}

BOOL isSiteAddress(NSString* input)
{
    if (![input length] || ![MHSearchEngine isAddress:input])
        return NO;
    NSString* address = [input rangeOfString:@"://"].location == NSNotFound ? [@"http://" stringByAppendingString:input] : input;
    mh::net::Url url;
    return mh::net::Url::parse(viewOf(address), nullptr, url) && (url.scheme() == "http" || url.scheme() == "https") && !url.hostname().isEmpty();
}

}

@interface MHMinimalBrowserController (SettingsSupport)

- (void)presentPanel:(UIView*)panel;
- (void)closePanel;
- (void)sendScreen;
- (void)toggleBarHiding;
- (void)changeInterfaceText;
- (void)showNotice:(NSString*)text;
- (void)showMenuItems:(NSArray*)items title:(NSString*)title anchor:(CGRect)anchor;
- (void)confirm:(NSString*)question message:(NSString*)message button:(NSString*)button input:(NSString*)input action:(SEL)action;
- (NSString*)currentAddress;
- (void)clearContent;
- (void)reload:(id)sender;
- (CGFloat)topInset;

@end

@interface MHMinimalBrowserController (SettingsActions)

- (NSArray*)settingGroups;
- (void)createSettingsPanel;
- (void)updateSettings;
- (void)showSettingChoices:(NSArray*)items forSetting:(MHSetting*)setting;
- (void)showAppearances:(MHSetting*)setting;
- (void)showSearchEngines:(MHSetting*)setting;
- (void)chooseSearchEngine:(MHSearchEngine*)engine;
- (void)showLanguages:(MHSetting*)setting;
- (void)chooseLanguage:(MHLanguage*)language;
- (void)showHomeChoices:(MHSetting*)setting;
- (void)chooseHome:(NSString*)address;
- (void)askHomeAddress;
- (void)acceptHomeAddress:(NSString*)input;
- (void)adBlockingChanged:(MHSetting*)setting;
- (void)showZoomLevels:(MHSetting*)setting;
- (void)chooseZoom:(NSNumber*)percent;
- (void)askClearingHistory;
- (void)askClearingSiteData;
- (void)popupBlockingChanged:(MHSetting*)setting;
- (void)desktopDefaultChanged:(MHSetting*)setting;
- (void)imageLoadingChanged:(MHSetting*)setting;
- (void)scriptsChanged:(MHSetting*)setting;
- (void)applyPagePreferences:(const mh::page::Preferences&)preferences reloading:(BOOL)reloading;
- (void)reloadShownPage;

@end

@implementation MHMinimalBrowserController (Settings)

- (NSArray*)settingGroups
{
    MHLanguage* language = [MHLanguage chosenLanguage];
    NSString* home = [MHPreferences homeAddress];
    const mh::page::Preferences preferences = [MHPreferences pagePreferences];
    NSArray* search = [NSArray arrayWithObjects:
        [MHSetting choiceWithTitle:NSLocalizedString(@"Search engine", nil) value:[MHSearchEngine selectedEngine].name glyph:searchGlyph action:@selector(showSearchEngines:)],
        [MHSetting choiceWithTitle:NSLocalizedString(@"Home page", nil) value:home ? home : NSLocalizedString(@"Start page", nil) glyph:homeGlyph action:@selector(showHomeChoices:)], nil];
    NSArray* appearance = [NSArray arrayWithObjects:
        [MHSetting choiceWithTitle:NSLocalizedString(@"Theme", nil) value:lightAppearance() ? NSLocalizedString(@"Light", nil) : NSLocalizedString(@"Dark", nil) glyph:contrastGlyph action:@selector(showAppearances:)],
        [MHSetting choiceWithTitle:NSLocalizedString(@"Language", nil) value:language ? language.name : NSLocalizedString(@"System language", nil) glyph:globeGlyph action:@selector(showLanguages:)],
        [MHSetting choiceWithTitle:NSLocalizedString(@"Page zoom", nil) value:zoomText([MHPreferences pageZoom]) glyph:textSizeGlyph action:@selector(showZoomLevels:)],
        [MHSetting switchWithTitle:NSLocalizedString(@"Hide the bars when scrolling", nil) detail:nil glyph:barsGlyph on:!_fixedBars action:@selector(toggleBarHiding)], nil];
    NSMutableArray* protection = [NSMutableArray array];
    if (_contentBlocker)
        [protection addObject:[MHSetting switchWithTitle:NSLocalizedString(@"Ad blocking", nil) detail:nil glyph:shieldGlyph on:_contentBlocker.enabled action:@selector(adBlockingChanged:)]];
    [protection addObject:[MHSetting switchWithTitle:NSLocalizedString(@"Block pop-ups", nil) detail:NSLocalizedString(@"New tabs open only when you tap", nil)
        glyph:popupGlyph on:preferences.blocksPopups action:@selector(popupBlockingChanged:)]];
    NSArray* sites = [NSArray arrayWithObjects:
        [MHSetting switchWithTitle:NSLocalizedString(@"Always desktop version", nil) detail:NSLocalizedString(@"On all sites except the chosen ones", nil)
            glyph:desktopGlyph on:_desktopSites.byDefault action:@selector(desktopDefaultChanged:)],
        [MHSetting switchWithTitle:NSLocalizedString(@"Load images", nil) detail:NSLocalizedString(@"Turn off to save traffic", nil)
            glyph:pictureGlyph on:preferences.loadsImages action:@selector(imageLoadingChanged:)],
        [MHSetting switchWithTitle:@"JavaScript" detail:NSLocalizedString(@"Many sites break without it", nil)
            glyph:codeGlyph on:preferences.runsScripts action:@selector(scriptsChanged:)], nil];
    NSArray* data = [NSArray arrayWithObjects:
        [MHSetting commandWithTitle:NSLocalizedString(@"Clear history", nil) detail:NSLocalizedString(@"Visited pages and recently closed tabs", nil) glyph:clockGlyph action:@selector(askClearingHistory)],
        [MHSetting commandWithTitle:NSLocalizedString(@"Clear site data", nil) detail:NSLocalizedString(@"Sign-ins, cookies, saved data and cache", nil) glyph:trashGlyph action:@selector(askClearingSiteData)], nil];
    return [NSArray arrayWithObjects:
        [MHSettingGroup groupWithTitle:NSLocalizedString(@"Search and home page", nil) settings:search],
        [MHSettingGroup groupWithTitle:NSLocalizedString(@"Appearance", nil) settings:appearance],
        [MHSettingGroup groupWithTitle:NSLocalizedString(@"Protection", nil) settings:protection],
        [MHSettingGroup groupWithTitle:NSLocalizedString(@"Websites", nil) settings:sites],
        [MHSettingGroup groupWithTitle:NSLocalizedString(@"Data", nil) settings:data],
        [self updateSettingGroup], nil];
}

- (void)createSettingsPanel
{
    _settingsView.target = nil;
    [_settingsView release];
    _settingsView = [[MHSettingsView alloc] initWithFrame:CGRectZero];
    _settingsView.target = self;
    [self updateSettings];
    MHPanelView* panel = [[MHPanelView alloc] initWithTitle:NSLocalizedString(@"Settings", nil) contentView:_settingsView target:self doneAction:@selector(closePanel)];
    [panel useLargeTitleWithColumnInset:^(CGFloat width) { return [MHSettingsView columnInsetForWidth:width]; }];
    panel.topInset = [self topInset];
    _panel = panel;
}

- (void)showSettings
{
    if (_panel || _tabsPanel)
        return;
    [_addressField resignFirstResponder];
    [_findBar endEditing:YES];
    [self createSettingsPanel];
    [self presentPanel:_panel];
}

- (void)updateSettings
{
    const CGPoint offset = _settingsView.contentOffset;
    [_settingsView setGroups:[self settingGroups] version:versionText() note:_contentBlocker ? NSLocalizedString(@"Ad filters: AdAway and RU AdList, CC BY 3.0 licence", nil) : nil];
    if (offset.y > 0)
        _settingsView.contentOffset = offset;
}

- (void)showSettingChoices:(NSArray*)items forSetting:(MHSetting*)setting
{
    [self showMenuItems:items title:setting.title anchor:[self.view convertRect:[_settingsView rectOfSettingWithAction:setting.action] fromView:_settingsView]];
}

- (void)showAppearances:(MHSetting*)setting
{
    [self showSettingChoices:[NSArray arrayWithObjects:
        [MHMenuItem choiceWithTitle:NSLocalizedString(@"Dark", nil) picture:appearancePreview(false) selected:!lightAppearance() action:@selector(chooseAppearance:) value:[NSNumber numberWithBool:NO]],
        [MHMenuItem choiceWithTitle:NSLocalizedString(@"Light", nil) picture:appearancePreview(true) selected:lightAppearance() action:@selector(chooseAppearance:) value:[NSNumber numberWithBool:YES]], nil] forSetting:setting];
}

- (void)showSearchEngines:(MHSetting*)setting
{
    NSMutableArray* items = [NSMutableArray array];
    for (MHSearchEngine* engine in [MHSearchEngine availableEngines])
        [items addObject:[MHMenuItem choiceWithTitle:engine.name picture:nil selected:engine == [MHSearchEngine selectedEngine] action:@selector(chooseSearchEngine:) value:engine]];
    [self showSettingChoices:items forSetting:setting];
}

- (void)chooseSearchEngine:(MHSearchEngine*)engine
{
    [MHSearchEngine selectEngine:engine];
    [self updateSettings];
}

- (void)showLanguages:(MHSetting*)setting
{
    MHLanguage* chosen = [MHLanguage chosenLanguage];
    NSMutableArray* items = [NSMutableArray arrayWithObject:[MHMenuItem choiceWithTitle:NSLocalizedString(@"System language", nil) picture:nil selected:!chosen action:@selector(chooseLanguage:) value:nil]];
    for (MHLanguage* language in [MHLanguage availableLanguages])
        [items addObject:[MHMenuItem choiceWithTitle:language.name picture:nil selected:language == chosen action:@selector(chooseLanguage:) value:language]];
    [self showSettingChoices:items forSetting:setting];
}

- (void)chooseLanguage:(MHLanguage*)language
{
    if (language == [MHLanguage chosenLanguage])
        return;
    [MHLanguage chooseLanguage:language];
    [self changeInterfaceText];
}

- (void)rebuildSettings
{
    if (!_settingsView)
        return;
    UIView* previous = _panel;
    const CGPoint offset = _settingsView.contentOffset;
    [self createSettingsPanel];
    _panel.frame = previous.frame;
    [_panel layoutIfNeeded];
    _settingsView.contentOffset = offset;
    [self.view insertSubview:_panel aboveSubview:previous];
    [previous removeFromSuperview];
    [previous release];
}

- (void)showHomeChoices:(MHSetting*)setting
{
    NSString* home = [MHPreferences homeAddress];
    NSString* current = [self currentAddress];
    NSMutableArray* items = [NSMutableArray arrayWithObject:[MHMenuItem choiceWithTitle:NSLocalizedString(@"Start page", nil) picture:nil selected:!home action:@selector(chooseHome:) value:nil]];
    if (current)
        [items addObject:[MHMenuItem choiceWithTitle:NSLocalizedString(@"Current page", nil) picture:nil selected:[current isEqualToString:home] action:@selector(chooseHome:) value:current]];
    [items addObject:[MHMenuItem choiceWithTitle:NSLocalizedString(@"Other address", nil) picture:nil selected:home && ![home isEqualToString:current] action:@selector(askHomeAddress) value:nil]];
    [self showSettingChoices:items forSetting:setting];
}

- (void)chooseHome:(NSString*)address
{
    [MHPreferences setHomeAddress:address];
    [self updateSettings];
}

- (void)askHomeAddress
{
    NSString* home = [MHPreferences homeAddress];
    [self confirm:NSLocalizedString(@"Address of the home page", nil) message:nil button:NSLocalizedString(@"Save", nil) input:home ? home : @"" action:@selector(acceptHomeAddress:)];
}

- (void)acceptHomeAddress:(NSString*)input
{
    NSString* address = [input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (isSiteAddress(address))
        [self chooseHome:address];
    else
        [self showNotice:NSLocalizedString(@"This is not a site address", nil)];
}

- (void)openHome
{
    [self openAddress:[MHPreferences homeAddress]];
}

- (void)openHomeIfBlank
{
    MHTab* tab = _session.tabList.selectedTab;
    if (!_hasContent && !_loading && !tab.confidential && ![tab.history count] && [MHPreferences homeAddress])
        [self openHome];
}

- (void)adBlockingChanged:(MHSetting*)setting
{
    _contentBlocker.enabled = setting.on;
}

- (void)showZoomLevels:(MHSetting*)setting
{
    const NSInteger selected = [MHPreferences pageZoom];
    NSMutableArray* items = [NSMutableArray array];
    for (NSNumber* level in [MHPreferences zoomLevels])
        [items addObject:[MHMenuItem choiceWithTitle:zoomText([level integerValue]) picture:nil selected:[level integerValue] == selected action:@selector(chooseZoom:) value:level]];
    [self showSettingChoices:items forSetting:setting];
}

- (void)chooseZoom:(NSNumber*)percent
{
    if ([percent integerValue] == [MHPreferences pageZoom])
        return;
    [MHPreferences setPageZoom:[percent integerValue]];
    NSString* address = [_committedAddress copy];
    const BOOL shown = _hasContent;
    [self clearContent];
    [_chosenScales removeAllObjects];
    _pageZoom = static_cast<float>([percent integerValue]) / 100;
    [_committedAddress release];
    _committedAddress = address;
    [self sendScreen];
    if (shown)
        [self reload:nil];
    [self updateSettings];
}

- (void)askClearingHistory
{
    [self confirm:NSLocalizedString(@"Clear history?", nil) message:nil button:NSLocalizedString(@"Clear", nil) input:nil action:@selector(clearHistory)];
}

- (void)askClearingSiteData
{
    [self confirm:NSLocalizedString(@"Clear site data? You will have to sign in to sites again.", nil) message:nil button:NSLocalizedString(@"Clear", nil) input:nil action:@selector(clearSiteData)];
}

- (void)popupBlockingChanged:(MHSetting*)setting
{
    mh::page::Preferences preferences = [MHPreferences pagePreferences];
    preferences.blocksPopups = setting.on;
    [self applyPagePreferences:preferences reloading:NO];
}

- (void)imageLoadingChanged:(MHSetting*)setting
{
    mh::page::Preferences preferences = [MHPreferences pagePreferences];
    preferences.loadsImages = setting.on;
    [self applyPagePreferences:preferences reloading:YES];
}

- (void)scriptsChanged:(MHSetting*)setting
{
    mh::page::Preferences preferences = [MHPreferences pagePreferences];
    preferences.runsScripts = setting.on;
    [self applyPagePreferences:preferences reloading:YES];
}

- (void)applyPagePreferences:(const mh::page::Preferences&)preferences reloading:(BOOL)reloading
{
    [MHPreferences setPagePreferences:preferences];
    [self sendScreen];
    if (reloading)
        [self reloadShownPage];
}

- (void)desktopDefaultChanged:(MHSetting*)setting
{
    _desktopSites.byDefault = setting.on;
    [self reloadShownPage];
}

- (void)toggleDesktop
{
    NSString* address = [self currentAddress];
    const BOOL confidential = _session.tabList.selectedTab.confidential;
    [_desktopSites setDesktop:![_desktopSites wantsDesktopOnAddress:address confidential:confidential] onAddress:address confidential:confidential];
    [self reloadShownPage];
}

- (void)reloadShownPage
{
    if (_started && [self currentAddress])
        [self reload:nil];
}

@end
