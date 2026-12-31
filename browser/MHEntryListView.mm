#import "MHEntryListView.h"

#import "MHAppearance.h"
#import "MHSiteIconView.h"

using namespace mh::browser;

namespace {

constexpr CGFloat kRowHeight = 48;
constexpr CGFloat kTitleFontSize = 15;
constexpr CGFloat kDetailFontSize = 12;
constexpr CGFloat kEmptyTextInset = 24;
constexpr CGFloat kSideInset = 16;
constexpr CGFloat kRemoveButtonWidth = 44;
constexpr CGFloat kIconSide = 28;
constexpr CGFloat kIconSpacing = 12;

}

@interface MHEntryCell : UITableViewCell {
    MHSiteIconView* _siteIcon;
}

- (void)showIconOfAddress:(NSString*)address;

@end

@implementation MHEntryCell

- (void)dealloc
{
    [_siteIcon release];
    [super dealloc];
}

- (void)showIconOfAddress:(NSString*)address
{
    if (address && !_siteIcon) {
        _siteIcon = [[MHSiteIconView alloc] initWithFrame:CGRectMake(kSideInset, (kRowHeight - kIconSide) / 2, kIconSide, kIconSide)];
        [self.contentView addSubview:_siteIcon];
    }
    _siteIcon.address = address;
    _siteIcon.hidden = !address;
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGFloat inset = _siteIcon && !_siteIcon.hidden ? kSideInset + kIconSide + kIconSpacing : kSideInset;
    const CGFloat width = MAX(0, self.contentView.bounds.size.width - inset - kSideInset);
    for (UILabel* label in [NSArray arrayWithObjects:self.textLabel, self.detailTextLabel, nil]) {
        CGRect frame = label.frame;
        frame.origin.x = inset;
        frame.size.width = width;
        label.frame = frame;
    }
}

@end

@implementation MHListEntry

@synthesize title = _title;
@synthesize detail = _detail;
@synthesize value = _value;
@synthesize iconAddress = _iconAddress;

+ (MHListEntry*)entryWithTitle:(NSString*)title detail:(NSString*)detail value:(id)value
{
    MHListEntry* entry = [[[self alloc] init] autorelease];
    entry->_title = [title copy];
    entry->_detail = [detail copy];
    entry->_value = [value retain];
    return entry;
}

- (void)dealloc
{
    [_title release];
    [_detail release];
    [_value release];
    [_iconAddress release];
    [super dealloc];
}

@end

@interface MHEntryListView ()

- (void)updateEmptyLabel;
- (void)showEntry:(MHListEntry*)entry inCell:(UITableViewCell*)cell;
- (UIButton*)createRemoveButton;
- (void)removeRow:(UIButton*)button;

@end

@implementation MHEntryListView

@synthesize delegate = _delegate;

- (id)initWithFrame:(CGRect)frame emptyText:(NSString*)emptyText
{
    self = [super initWithFrame:frame];
    if (!self)
        return nil;
    self.backgroundColor = baseColor();
    _entries = [[NSMutableArray alloc] init];
    _tableView = [[UITableView alloc] initWithFrame:self.bounds style:UITableViewStylePlain];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.backgroundColor = baseColor();
    _tableView.separatorColor = raisedColor();
    _tableView.indicatorStyle = indicatorStyle();
    _tableView.rowHeight = kRowHeight;
    _tableView.tableFooterView = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [self addSubview:_tableView];
    _emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _emptyLabel.backgroundColor = [UIColor clearColor];
    _emptyLabel.textColor = secondaryTextColor();
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
    _emptyLabel.text = emptyText;
    [self addSubview:_emptyLabel];
    return self;
}

- (void)dealloc
{
    _tableView.dataSource = nil;
    _tableView.delegate = nil;
    [_tableView release];
    [_emptyLabel release];
    [_entries release];
    [super dealloc];
}

- (void)layoutSubviews
{
    [super layoutSubviews];
    const CGSize size = self.bounds.size;
    _emptyLabel.frame = CGRectMake(kEmptyTextInset, 0, MAX(0, size.width - kEmptyTextInset * 2), size.height);
}

- (void)updateEmptyLabel
{
    _emptyLabel.hidden = [_entries count] != 0;
}

- (void)setEntries:(NSArray*)entries
{
    const BOOL sameRows = [entries count] == [_entries count];
    [_entries setArray:entries];
    [self updateEmptyLabel];
    if (!sameRows) {
        [_tableView reloadData];
        return;
    }
    for (NSIndexPath* indexPath in [_tableView indexPathsForVisibleRows])
        [self showEntry:[_entries objectAtIndex:static_cast<NSUInteger>(indexPath.row)] inCell:[_tableView cellForRowAtIndexPath:indexPath]];
}

- (NSInteger)tableView:(UITableView*)tableView numberOfRowsInSection:(NSInteger)section
{
    return static_cast<NSInteger>([_entries count]);
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath
{
    static NSString* const identifier = @"entry";
    UITableViewCell* cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[[MHEntryCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier] autorelease];
        cell.selectedBackgroundView = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
        cell.selectedBackgroundView.backgroundColor = raisedColor();
        cell.textLabel.font = [UIFont systemFontOfSize:kTitleFontSize];
        cell.textLabel.textColor = textColor();
        cell.detailTextLabel.font = [UIFont systemFontOfSize:kDetailFontSize];
        cell.detailTextLabel.textColor = secondaryTextColor();
    }
    [self showEntry:[_entries objectAtIndex:static_cast<NSUInteger>(indexPath.row)] inCell:cell];
    return cell;
}

- (void)showEntry:(MHListEntry*)entry inCell:(UITableViewCell*)cell
{
    cell.textLabel.text = [entry.title length] ? entry.title : entry.detail;
    cell.detailTextLabel.text = entry.detail;
    [static_cast<MHEntryCell*>(cell) showIconOfAddress:entry.iconAddress];
    const BOOL removable = [_delegate respondsToSelector:@selector(entryList:canRemoveEntry:)] && [_delegate entryList:self canRemoveEntry:entry];
    if (!removable)
        cell.accessoryView = nil;
    else if (!cell.accessoryView)
        cell.accessoryView = [self createRemoveButton];
    [cell setNeedsLayout];
}

- (void)tableView:(UITableView*)tableView willDisplayCell:(UITableViewCell*)cell forRowAtIndexPath:(NSIndexPath*)indexPath
{
    cell.backgroundColor = baseColor();
}

- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [_delegate entryList:self didSelectEntry:[[[_entries objectAtIndex:static_cast<NSUInteger>(indexPath.row)] retain] autorelease]];
}

- (UIButton*)createRemoveButton
{
    UIButton* button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(0, 0, kRemoveButtonWidth, kRowHeight);
    [button setImage:closeGlyph(secondaryTextColor()) forState:UIControlStateNormal];
    [button setImage:closeGlyph(textColor()) forState:UIControlStateHighlighted];
    button.accessibilityLabel = NSLocalizedString(@"Delete", nil);
    [button addTarget:self action:@selector(removeRow:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)removeRow:(UIButton*)button
{
    NSIndexPath* indexPath = [_tableView indexPathForRowAtPoint:[_tableView convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) fromView:button]];
    if (indexPath)
        [_delegate entryList:self didRequestRemovalOfEntry:[[[_entries objectAtIndex:static_cast<NSUInteger>(indexPath.row)] retain] autorelease]];
}

- (void)removeEntry:(MHListEntry*)entry
{
    const NSUInteger index = [_entries indexOfObjectIdenticalTo:entry];
    if (index == NSNotFound)
        return;
    [_entries removeObjectAtIndex:index];
    [_tableView deleteRowsAtIndexPaths:[NSArray arrayWithObject:[NSIndexPath indexPathForRow:static_cast<NSInteger>(index) inSection:0]] withRowAnimation:UITableViewRowAnimationFade];
    [self updateEmptyLabel];
}

@end
