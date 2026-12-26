#import "OAGPXImportDestinationViewController.h"
#import "OARootViewController.h"
#import "OASimpleTableViewCell.h"
#import "GeneratedAssetSymbols.h"
#import "Localization.h"
#import "OsmAnd_Maps-Swift.h"

static NSString * const kImportDescriptionKey = @"import_gpx_file_description";

@interface OAGPXImportDestinationViewController ()

@property (nonatomic) CGFloat sheetHeight;

@end

@implementation OAGPXImportDestinationViewController
{
    NSString *_fileName;
    NSInteger _pointsCount;
    void (^_completion)(EOAGPXImportDestination);
}

- (instancetype)initWithFileName:(NSString *)fileName
                     pointsCount:(NSInteger)pointsCount
                      completion:(void (^)(EOAGPXImportDestination))completion
{
    self = [super init];
    if (self)
    {
        _fileName = [fileName copy];
        _pointsCount = pointsCount;
        _completion = [completion copy];
    }
    return self;
}

#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 270100
- (UIVerticalBarBehavior)preferredVerticalBarBehavior API_AVAILABLE(ios(27.1))
{
    return UIVerticalBarBehaviorDisabled;
}
#endif

- (void)onContentSizeChanged:(NSNotification *)notification
{
    [super onContentSizeChanged:notification];
    [self.view setNeedsLayout];
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        [self.view setNeedsLayout];
    }];
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (@available(iOS 16.0, *))
    {
        if (!self.tableView.tableHeaderView)
            return;

        [self.tableView layoutIfNeeded];
        CGFloat height = ceil(self.tableView.adjustedContentInset.top + CGRectGetMaxY([self.tableView rectForSection:0]));
        if (height == _sheetHeight)
            return;

        UISheetPresentationController *sheet = self.navigationController.sheetPresentationController;
        BOOL hasCompactDetent = _sheetHeight > 0;
        _sheetHeight = height;
        if (hasCompactDetent)
        {
            dispatch_async(dispatch_get_main_queue(), ^{
                [sheet invalidateDetents];
            });
            return;
        }

        __weak __typeof(self) weakSelf = self;
        UISheetPresentationControllerDetent *compact = [UISheetPresentationControllerDetent customDetentWithIdentifier:nil resolver:^CGFloat(id<UISheetPresentationControllerDetentResolutionContext> context) {
            return MIN(weakSelf.sheetHeight, context.maximumDetentValue);
        }];
        sheet.detents = @[compact, UISheetPresentationControllerDetent.largeDetent];
        sheet.selectedDetentIdentifier = compact.identifier;
    }
}

- (void)viewDidDisappear:(BOOL)animated
{
    [super viewDidDisappear:animated];
    if (_completion && !OARootViewController.instance.movingBetweenWindowScenes
        && (self.isBeingDismissed || self.navigationController.isBeingDismissed))
    {
        _completion(EOAGPXImportDestinationCancel);
        _completion = nil;
    }
}

- (NSString *)getTitle
{
    return OALocalizedString(@"shared_string_import");
}

- (UIBarButtonItem *)systemLeftBarButtonItem
{
    return [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose target:self action:@selector(onLeftNavbarButtonPressed)];
}

- (NSAttributedString *)getTableHeaderDescriptionAttr
{
    NSString *format = NSLocalizedString(kImportDescriptionKey, nil);
    if ([format isEqualToString:kImportDescriptionKey])
    {
        NSBundle *english = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"en" ofType:@"lproj"]];
        format = [english localizedStringForKey:kImportDescriptionKey value:nil table:nil];
    }
    NSString *text = [NSString localizedStringWithFormat:format, (long)_pointsCount, _fileName];
    UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    NSMutableAttributedString *description = [[NSMutableAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: [UIColor colorNamed:ACColorNameTextColorPrimary]
    }];
    NSRange fileRange = [text rangeOfString:_fileName];
    if (fileRange.location != NSNotFound)
        [description addAttribute:NSFontAttributeName value:[UIFont boldSystemFontOfSize:font.pointSize] range:fileRange];
    NSRange lineBreak = [text rangeOfString:@"\n" options:NSBackwardsSearch];
    if (lineBreak.location != NSNotFound)
    {
        NSRange hintRange = NSMakeRange(NSMaxRange(lineBreak), text.length - NSMaxRange(lineBreak));
        [description addAttribute:NSForegroundColorAttributeName value:[UIColor colorNamed:ACColorNameTextColorSecondary] range:hintRange];
    }
    return description;
}

- (BOOL)hideFirstHeader
{
    return YES;
}

- (CGFloat)getCustomHeightForFooter:(NSInteger)section
{
    return CGFLOAT_MIN;
}

- (void)registerCells
{
    [self addCell:OASimpleTableViewCell.getCellIdentifier];
}

- (NSInteger)sectionsCount
{
    return 1;
}

- (NSInteger)rowsCount:(NSInteger)section
{
    return 2;
}

- (UITableViewCell *)getRow:(NSIndexPath *)indexPath
{
    OASimpleTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:OASimpleTableViewCell.getCellIdentifier forIndexPath:indexPath];
    BOOL favorites = indexPath.row == EOAGPXImportDestinationFavorites;
    [cell descriptionVisibility:NO];
    cell.titleLabel.numberOfLines = 0;
    cell.titleLabel.text = favorites ? OALocalizedString(@"import_as_favorites") : OALocalizedString(@"import_as_gpx");
    cell.leftIconView.image = [UIImage templateImageNamed:favorites ? ACImageNameIcCustomFavorites : ACImageNameIcCustomTrip];
    cell.leftIconView.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    cell.isAccessibilityElement = YES;
    cell.accessibilityLabel = cell.titleLabel.text;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    return cell;
}

- (void)onRowSelected:(NSIndexPath *)indexPath
{
    [self finishWithDestination:(EOAGPXImportDestination)indexPath.row];
}

- (void)onLeftNavbarButtonPressed
{
    [self finishWithDestination:EOAGPXImportDestinationCancel];
}

- (void)finishWithDestination:(EOAGPXImportDestination)destination
{
    if (!_completion)
        return;

    void (^completion)(EOAGPXImportDestination) = _completion;
    _completion = nil;
    [self dismissViewControllerAnimated:YES completion:^{
        completion(destination);
    }];
}

@end
