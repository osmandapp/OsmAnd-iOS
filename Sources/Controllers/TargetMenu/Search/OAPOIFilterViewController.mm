//
//  OAPOIFilterViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 04/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAPOIFilterViewController.h"
#import "OAPOIUIFilter.h"
#import "Localization.h"
#import "OAPOIFiltersHelper.h"
#import "OACustomPOIViewController.h"
#import "OAPOIHelper.h"
#import "OAPOIBaseType.h"
#import "OAPOICategory.h"
#import "OAPOIType.h"
#import "OAPOIFilter.h"
#import "OAUtilities.h"
#import "OARootViewController.h"
#import "OARightIconTableViewCell.h"
#import "OASwitchTableViewCell.h"
#import "OASimpleTableViewCell.h"
#import "OAInputTableViewCell.h"
#import "OASizes.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"
#import "OAQuickSearchHelper.h"
#import "OASearchUICore.h"
#import "OASearchPhrase.h"
#import "OAPOI.h"
#import "QuadRect.h"
#import "OAPoiUIFilterDataProviderWrapper.h"

#include <OsmAndCore/Utilities.h>

static const int kPlacesCountRadius = 10000;
static const NSTimeInterval kRecountDelay = 0.5;
static const NSInteger kMaxValuesWithPlaces = 5;
static NSString * const kOtherCategories = @"poi_filter_other_categories";
static const NSInteger kCountBadgeTag = 0x5C0;

typedef enum
{
    GROUP_HEADER,
    SWITCH_ITEM,
    BUTTON_ITEM,
    
} OAPOIFilterListItemType;

@interface OAPOIFilterListItem : NSObject

@property (nonatomic) OAPOIFilterListItemType type;
@property (nonatomic) UIImage *icon;
@property (nonatomic) NSString *text;
@property (nonatomic) int groupIndex;
@property (nonatomic) BOOL expandable;
@property (nonatomic) BOOL expanded;
@property (nonatomic) BOOL checked;
@property (nonatomic) NSString *category;
@property (nonatomic) NSString *keyName;
@property (nonatomic) NSInteger count;

- (instancetype)initWithType:(OAPOIFilterListItemType)type icon:(UIImage *)icon text:(NSString *)text groupIndex:(int)groupIndex expandable:(BOOL)expandable expanded:(BOOL)expanded checked:(BOOL)checked category:(NSString *)category keyName:(NSString *)keyName;

@end
    
@implementation OAPOIFilterListItem

- (instancetype)initWithType:(OAPOIFilterListItemType)type icon:(UIImage *)icon text:(NSString *)text groupIndex:(int)groupIndex expandable:(BOOL)expandable expanded:(BOOL)expanded checked:(BOOL)checked category:(NSString *)category keyName:(NSString *)keyName
{
    self = [super init];
    if (self)
    {
        self.type = type;
        self.icon = icon;
        self.text = text;
        self.groupIndex = groupIndex;
        self.expandable = expandable;
        self.expanded = expanded;
        self.checked = checked;
        self.category = category;
        self.keyName = keyName;
        self.count = -1;
    }
    return self;
}

@end


@interface OAPOIFilterViewController () <UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate, OAPOIFilterRefreshDelegate>

@property (weak, nonatomic) IBOutlet UITableView *tableView;
@property (weak, nonatomic) IBOutlet UIView *topView;
@property (weak, nonatomic) IBOutlet UIButton *btnClose;
@property (weak, nonatomic) IBOutlet UILabel *textView;
@property (weak, nonatomic) IBOutlet UILabel *descView;
@property (weak, nonatomic) IBOutlet UIButton *btnMore;

@property (weak, nonatomic) IBOutlet UIView *applyView;
@property (weak, nonatomic) IBOutlet UIButton *applyButton;

@end

@implementation OAPOIFilterViewController
{
    OAPOIUIFilter *_filter;
    
    NSString *_nameFilterText;
    NSString *_nameFilterTextOrig;

    NSMutableSet<NSString *> *_selectedPoiAdditionals;
    NSMutableSet<NSString *> *_selectedPoiAdditionalsOrig;
    NSMutableArray<NSString *> *_collapsedCategories;
    NSMutableArray<NSString *> *_showAllCategories;
    NSMutableArray<NSString *> *_showAllCountedCategories;
    NSMutableSet<NSString *> *_countCollapsedCategories;
    NSDictionary<NSString *, NSNumber *> *_placesCounts;
    NSDictionary<NSString *, NSNumber *> *_categoryPlacesCounts;
    NSUInteger _placesCountRequest;
    NSUInteger _recountRequest;

    OAPOIFiltersHelper *_helper;
    
    NSDictionary<NSNumber *, NSMutableArray<OAPOIFilterListItem *> *> *_groups;
    
    UIBarButtonItem *_applyBarButton;
    UIBarButtonItem *_moreBarButton;

    UIPanGestureRecognizer *_tblMove;
}

- (instancetype)initWithFilter:(OAPOIUIFilter * _Nonnull)filter filterByName:(NSString * _Nullable)filterByName
{
    self = [super init];
    if (self)
    {
        _helper = [OAPOIFiltersHelper sharedInstance];
        
        if (!filterByName)
            filterByName = @"";
        
        _nameFilterText = filterByName;
        _nameFilterTextOrig = filterByName;
        
        if( filter)
        {
            _filter = filter;
        }
        else
        {
            _filter = [_helper getCustomPOIFilter];
            [_filter clearFilter];
        }
        
        _selectedPoiAdditionals = [NSMutableSet set];
        _selectedPoiAdditionalsOrig = [NSMutableSet set];
        _collapsedCategories = [NSMutableArray array];
        _showAllCategories = [NSMutableArray array];
        _showAllCountedCategories = [NSMutableArray array];
        _countCollapsedCategories = [NSMutableSet set];

        [self processFilterFields];
        [self initListItems];

        _selectedPoiAdditionalsOrig = [NSMutableSet setWithSet:_selectedPoiAdditionals];
        
        [self updateGroups];
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    
    _tblMove = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                       action:@selector(moveGestureDetected:)];
    _tblMove.delegate = self;

    _topView.hidden = YES;
    _applyView.hidden = YES;
    [self setupNavigationItem];

    _tableView.sectionHeaderHeight = 0.001;
    _tableView.sectionFooterHeight = 0.001;

    [self countPlaces];
}

- (void)setupNavigationItem
{
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithDefaultBackground];
    UIColor *opaqueBackgroundColor = self.navigationController.opaqueNavigationBarBackgroundColor;
    if (opaqueBackgroundColor)
    {
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = opaqueBackgroundColor;
        appearance.shadowColor = nil;
        appearance.shadowImage = nil;
    }
    UINavigationBarAppearance *scrollEdgeAppearance = [[UINavigationBarAppearance alloc] init];
    [scrollEdgeAppearance configureWithTransparentBackground];
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = scrollEdgeAppearance;
    self.navigationItem.compactScrollEdgeAppearance = scrollEdgeAppearance;

    [self updateTitleWithSubtitle:_filter.name];

    if (self.navigationController.viewControllers.firstObject == self)
    {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                              target:self
                                                                                              action:@selector(closePress:)];
        self.navigationItem.leftBarButtonItem.accessibilityLabel = OALocalizedString(@"shared_string_close");
    }
    _applyBarButton = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                                    target:self
                                                                    action:@selector(applyButtonPress:)];
    _applyBarButton.accessibilityLabel = OALocalizedString(@"shared_string_apply");
    _applyBarButton.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    _applyBarButton.enabled = NO;
    _moreBarButton = [[UIBarButtonItem alloc] initWithImage:[UIImage templateImageNamed:@"ic_navbar_overflow_menu_outlined"]
                                                      style:UIBarButtonItemStylePlain
                                                     target:self
                                                     action:@selector(morePress:)];
    _moreBarButton.accessibilityLabel = OALocalizedString(@"shared_string_options");
    self.navigationItem.rightBarButtonItems = @[_applyBarButton, _moreBarButton];
}

- (void)updateTitleWithSubtitle:(NSString *)subtitle
{
    [self.navigationItem setStackViewWithTitle:OALocalizedString(@"shared_string_filters")
                                    titleColor:UIColor.labelColor
                                     titleFont:[UIFont scaledSystemFontOfSize:17. weight:UIFontWeightSemibold maximumSize:22.]
                                      subtitle:subtitle
                                 subtitleColor:UIColor.secondaryLabelColor
                                  subtitleFont:[UIFont scaledSystemFontOfSize:13. maximumSize:18.]];
}

- (BOOL)isNavbarVisible
{
    return YES;
}

- (UIColor *)navbarButtonsTintColor
{
    if (@available(iOS 26.0, *))
        return UIColor.labelColor;
    return [UIColor colorNamed:ACColorNameIconColorActive];
}

-(void)viewWillAppear:(BOOL)animated
{
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    self.navigationController.navigationBar.tintColor = [self navbarButtonsTintColor];
    [self registerForKeyboardNotifications];
}

-(void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController)
        self.navigationController.navigationBar.tintColor = nil;
    [self unregisterKeyboardNotifications];
}

- (void)filterTextChanged:(id)sender
{
    UITextField *textField = (UITextField *)sender;
    _nameFilterText = textField.text;
    [self updateApplyButton];
    [self scheduleRecount];
}

- (void)scheduleRecount
{
    NSUInteger request = ++_recountRequest;
    __weak OAPOIFilterViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t) (kRecountDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        OAPOIFilterViewController *strongSelf = weakSelf;
        if (strongSelf && strongSelf->_recountRequest == request)
            [strongSelf countPlaces];
    });
}

-(void)moveGestureDetected:(id)sender
{
    OAInputTableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    if (cell)
        [cell.inputField resignFirstResponder];
}

// keyboard notifications register+process
- (void)registerForKeyboardNotifications
{
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillShow:)
                                                 name:UIKeyboardWillShowNotification object:nil];
    
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(keyboardWillBeHidden:)
                                                 name:UIKeyboardWillHideNotification object:nil];
}

- (void)unregisterKeyboardNotifications
{
    //unregister the keyboard notifications while not visible
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIKeyboardWillShowNotification
                                                  object:nil];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:UIKeyboardWillHideNotification
                                                  object:nil];
}

// Called when the UIKeyboardDidShowNotification is sent.
- (void)keyboardWillShow:(NSNotification*)aNotification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.view addGestureRecognizer:_tblMove];
    });
}

// Called when the UIKeyboardWillHideNotification is sent
- (void)keyboardWillBeHidden:(NSNotification*)aNotification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.view removeGestureRecognizer:_tblMove];
    });
}

- (IBAction)closePress:(id)sender
{
    [self dismissViewController];
}

#pragma mark - UIAdaptivePresentationControllerDelegate

- (BOOL)presentationControllerShouldDismiss:(UIPresentationController *)presentationController
{
    return self.navigationController.topViewController == self;
}

- (IBAction)morePress:(id)sender
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:_filter.name
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *actionSaveTitle = @"";

    if (![_filter isStandardFilter])
    {
        actionSaveTitle = OALocalizedString(@"edit_filter_save_as_menu_item");
        UIAlertAction *actionDelete = [UIAlertAction actionWithTitle:OALocalizedString(@"delete_filter")
            style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
                    [self showDeleteFilterScreen];
        }];
        UIAlertAction *actionEdit = [UIAlertAction actionWithTitle:OALocalizedString(@"edit_filter")
            style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
                    [self showEditCategoriesScreen];
          }];
        [alert addAction:actionDelete];
        [alert addAction:actionEdit];
    }
    else {
        actionSaveTitle = OALocalizedString(@"save_filter");
    }

    UIAlertAction *actionSave = [UIAlertAction actionWithTitle:actionSaveTitle
        style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [self applyFilterFields];
        if (self.delegate) {
            UIAlertController *saveDialog = [self.delegate createSaveFilterDialog:_filter customSaveAction:YES];
            UIAlertAction *actionSaveDialog = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *_Nonnull action) {
                [self.delegate searchByUIFilter:_filter newName:saveDialog.textFields[0].text willSaved:YES];
                [self dismissViewController];
            }];
            [saveDialog addAction:actionSaveDialog];
            [self presentViewController:saveDialog animated:YES completion:nil];
        }
    }];
    UIAlertAction *actionCancel = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel")
        style:UIAlertActionStyleCancel handler:nil];

    [alert addAction:actionSave];
    [alert addAction:actionCancel];

    [self setupPopover:alert];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showDeleteFilterScreen
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:OALocalizedString(@"edit_filter_delete_dialog_title")
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    UIAlertAction *actionDelete = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_yes")
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull action) {
        if (self.delegate && [self.delegate removeFilter: _filter]) {
            [self dismissViewController];
        }
      }];
    UIAlertAction* actionCancel = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_no")
        style:UIAlertActionStyleCancel handler:nil];

    [alert addAction:actionDelete];
    [alert addAction:actionCancel];

    [self setupPopover:alert];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)setupPopover:(UIAlertController *)alert {
    UIPopoverPresentationController *popPresenter = [alert popoverPresentationController];
    popPresenter.barButtonItem = _moreBarButton;
    popPresenter.permittedArrowDirections = UIPopoverArrowDirectionUp;
}

- (void)showEditCategoriesScreen
{
    OACustomPOIViewController *customPOIScreen = [[OACustomPOIViewController alloc] initWithFilter:_filter];
    customPOIScreen.delegate = self.delegate;
    customPOIScreen.refreshDelegate = self;
    [self.navigationController pushViewController:customPOIScreen animated:YES];
}

- (void) applyFilterFields
{
    NSMutableString *sb = [NSMutableString string];
    if (_nameFilterText.length > 0)
        [sb appendString:_nameFilterText];
    
    for (NSString *param in _selectedPoiAdditionals)
    {
        if (sb.length > 0)
            [sb appendString:@" "];
        
        [sb appendString:param];
    }
    [_filter setFilterByName:sb];
}

- (void) processFilterFields
{
    NSString __block *filterByName = _filter.filterByName;
    if (filterByName.length > 0)
    {
        int __block index;
        OAPOIHelper *poiTypes = [OAPOIHelper sharedInstance];
        NSDictionary<NSString *, OAPOIType *> *poiAdditionals = [_filter getPoiAdditionals];
        NSSet<NSString *> *excludedPoiAdditionalCategories = [self getExcludedPoiAdditionalCategories];
        NSArray<OAPOIType *> *otherAdditionalCategories = poiTypes.otherMapCategory.poiAdditionalsCategorized;
        
        if (![excludedPoiAdditionalCategories containsObject:@"opening_hours"])
        {
            NSString *keyNameOpen = [[OALocalizedString(@"shared_string_is_open") stringByReplacingOccurrencesOfString:@" " withString:@"_"] lowerCase];
            NSString *keyNameOpen24 = [[OALocalizedString(@"shared_string_is_open_24_7") stringByReplacingOccurrencesOfString:@" " withString:@"_"] lowerCase];
            index = [filterByName indexOf:keyNameOpen24];
            if (index != -1)
            {
                [_selectedPoiAdditionals addObject:keyNameOpen24];
                filterByName = [filterByName stringByReplacingOccurrencesOfString:keyNameOpen24 withString:@""];
            }
            index = [filterByName indexOf:keyNameOpen];
            if (index != -1)
            {
                [_selectedPoiAdditionals addObject:keyNameOpen];
                filterByName = [filterByName stringByReplacingOccurrencesOfString:keyNameOpen withString:@""];
            }
        }
        if (poiAdditionals)
        {
            NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *additionalsMap = [NSMutableDictionary dictionary];
            [self extractPoiAdditionals:[poiAdditionals allValues] additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];
            [self extractPoiAdditionals:otherAdditionalCategories additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];
            
            if (additionalsMap.count > 0)
            {
                [additionalsMap enumerateKeysAndObjectsUsingBlock:^(NSString * _Nonnull key, NSMutableArray<OAPOIType *> * _Nonnull value, BOOL * _Nonnull stop) {
                   
                    for (OAPOIType *poiType in value)
                    {
                        NSString *keyName = [[poiType.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] lowerCase];
                        index = [filterByName indexOf:keyName];
                        if (index != -1)
                        {
                            [_selectedPoiAdditionals addObject:keyName];
                            filterByName = [filterByName stringByReplacingOccurrencesOfString:keyName withString:@""];
                        }
                    }
                }];
            }
        }
        if ([filterByName trim].length > 0 && _nameFilterText.length == 0)
        {
            _nameFilterText = [filterByName trim];
            _nameFilterTextOrig = [NSString stringWithString:_nameFilterText];
        }
    }
}

- (void) extractPoiAdditionals:(NSArray<OAPOIType *> *)poiAdditionals additionalsMap:(NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *)additionalsMap excludedPoiAdditionalCategories:(NSSet<NSString *> *)excludedPoiAdditionalCategories extractAll:(BOOL)extractAll
{
    for (OAPOIType *poiType in poiAdditionals)
    {
        NSString *category = poiType.poiAdditionalCategory;
        if (!category)
            category = @"";

        if (excludedPoiAdditionalCategories && [excludedPoiAdditionalCategories containsObject:category])
            continue;
        
        if ([_collapsedCategories containsObject:category] && !extractAll)
        {
            if (![additionalsMap objectForKey:category])
                [additionalsMap setObject:[NSMutableArray array] forKey:category];
            
            continue;
        }
        BOOL showAll = [_showAllCategories containsObject:category] || extractAll;
        NSString *keyName = [[poiType.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] lowerCase];
        if (showAll || poiType.top || [_selectedPoiAdditionals containsObject:[keyName stringByReplacingOccurrencesOfString:@" " withString:@":"]])
        {
            NSMutableArray<OAPOIType *> *adds = [additionalsMap objectForKey:category];
            if (!adds)
            {
                adds = [NSMutableArray array];
                [additionalsMap setObject:adds forKey:category];
            }
            if (![adds containsObject:poiType])
                [adds addObject:poiType];
        }
    }
}
             
- (NSSet<NSString *> *) getExcludedPoiAdditionalCategories
{
    NSMutableSet<NSString *> *excludedPoiAdditionalCategories = [NSMutableSet set];
    if ([_filter getAcceptedTypes].count == 0)
        return excludedPoiAdditionalCategories;
    
    OAPOIHelper *poiTypes = [OAPOIHelper sharedInstance];
    OAPOICategory *topCategory = nil;
    if ([_filter.baseType isKindOfClass:[OAPOICategory class]])
        topCategory = (OAPOICategory *) _filter.baseType;
    else if ([_filter.baseType isKindOfClass:[OAPOIFilter class]])
        topCategory = ((OAPOIFilter *) _filter.baseType).category;
    else if ([_filter.baseType isKindOfClass:[OAPOIType class]])
        topCategory = ((OAPOIType *) _filter.baseType).category;
    
    NSMapTable<OAPOICategory *, NSMutableSet<NSString *> *> *accTypes = [_filter getAcceptedTypes];
    for (OAPOICategory *key in accTypes.keyEnumerator)
    {
        NSSet<NSString *> *value = [accTypes objectForKey:key];
        
        if (value != [OAPOIBaseType nullSet])
        {
            NSMutableSet<NSString *> *excluded = [NSMutableSet set];
            for (NSString *keyName in value) {
                OAPOIType *poiType = [poiTypes getPoiTypeByKeyInCategory:topCategory name:keyName];
                if (poiType)
                {
                    [self collectExcludedPoiAdditionalCategories:poiType excludedPoiAdditionalCategories:excluded];
                    if (!poiType.reference)
                    {
                        OAPOIFilter *poiFilter = poiType.filter;
                        if (poiFilter)
                            [self collectExcludedPoiAdditionalCategories:poiFilter excludedPoiAdditionalCategories:excluded];
                        
                        OAPOICategory *poiCategory = poiType.category;
                        if (poiCategory)
                            [self collectExcludedPoiAdditionalCategories:poiCategory excludedPoiAdditionalCategories:excluded];
                    }
                }
                if (excludedPoiAdditionalCategories.count == 0)
                    [excludedPoiAdditionalCategories addObjectsFromArray:[excluded allObjects]];
                else
                    [excludedPoiAdditionalCategories intersectSet:excluded];
                
                [excluded removeAllObjects];
            }
        }
    }
    
    if (topCategory && topCategory.excludedPoiAdditionalCategories)
        [excludedPoiAdditionalCategories addObjectsFromArray:topCategory.excludedPoiAdditionalCategories];
    
    return excludedPoiAdditionalCategories;
}

- (void) collectExcludedPoiAdditionalCategories:(OAPOIBaseType *)abstractPoiType excludedPoiAdditionalCategories:(NSMutableSet<NSString *> *)excludedPoiAdditionalCategories
{
    NSArray<NSString *> *categories = abstractPoiType.excludedPoiAdditionalCategories;
    if (categories)
        [excludedPoiAdditionalCategories addObjectsFromArray:categories];
}

- (void)countPlaces
{
    NSUInteger request = ++_placesCountRequest;
    OASearchPhrase *phrase = [[[OAQuickSearchHelper instance] getCore] getPhrase];
    QuadRect *rect = phrase ? [phrase getRadiusBBox31ToSearch:kPlacesCountRadius] : nil;
    NSDictionary<NSString *, OAPOIType *> *poiAdditionals = [_filter getPoiAdditionals];
    if (!rect || !poiAdditionals || [_filter isEmpty])
        return;

    NSSet<NSString *> *excludedPoiAdditionalCategories = [self getExcludedPoiAdditionalCategories];
    NSArray<OAPOIType *> *otherAdditionalCategories = [OAPOIHelper sharedInstance].otherMapCategory.poiAdditionalsCategorized;
    NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *additionalsMap = [NSMutableDictionary dictionary];
    [self extractPoiAdditionals:poiAdditionals.objectEnumerator.allObjects additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];
    [self extractPoiAdditionals:otherAdditionalCategories additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];

    double top = OsmAnd::Utilities::get31LatitudeY(rect.top);
    double left = OsmAnd::Utilities::get31LongitudeX(rect.left);
    double bottom = OsmAnd::Utilities::get31LatitudeY(rect.bottom);
    double right = OsmAnd::Utilities::get31LongitudeX(rect.right);
    OASearchPoiTypeFilter *filter = [_filter typeFilterSnapshot];
    OATopIndexFilter *additionalFilter = _filter.additionalFilter;
    OAAmenityNameFilter *savedNameFilter = [_filter getNameFilter:_nameFilterText];
    OAAmenityNameFilter *queryNameFilter = [_filter nameTextFilter:_nameFilterText];
    BOOL standardFilter = _filter.isStandardFilter;

    __weak OAPOIFilterViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSArray<OAPOI *> *amenities = [OAPoiUIFilterDataProviderWrapper searchAmenities:filter
                                                                       additionalFilter:additionalFilter
                                                                            topLatitude:top
                                                                         bottomLatitude:bottom
                                                                          leftLongitude:left
                                                                         rightLongitude:right
                                                                          includeTravel:NO
                                                                                matcher:nil
                                                                                publish:nil];

        OAPOIHelper *poiHelper = [OAPOIHelper sharedInstance];
        NSMapTable<OAPOIType *, OAPOIType *> *textPoiAdditionals = [NSMapTable strongToStrongObjectsMapTable];
        for (NSArray<OAPOIType *> *categoryPoiAdditionals in additionalsMap.allValues)
        {
            for (OAPOIType *poiType in categoryPoiAdditionals)
            {
                NSString *osmTag = [poiType getOsmTag];
                if (osmTag.length < poiType.name.length)
                {
                    OAPOIType *textPoiType = [poiHelper getTextPoiAdditionalByKey:osmTag];
                    if (textPoiType)
                        [textPoiAdditionals setObject:textPoiType forKey:poiType];
                }
            }
        }

        NSMutableDictionary<NSString *, NSNumber *> *counts = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, NSNumber *> *categoryCounts = [NSMutableDictionary dictionary];
        NSInteger placesCount = 0;
        for (OAPOI *amenity in amenities)
        {
            if (![savedNameFilter accept:amenity] || (standardFilter && ![queryNameFilter accept:amenity]))
                continue;

            placesCount++;
            MutableOrderedDictionary<NSString *, NSString *> *info = [amenity getAdditionalInfo];
            for (NSString *category in additionalsMap)
            {
                BOOL accepted = NO;
                for (OAPOIType *poiType in additionalsMap[category])
                {
                    if ([OAPOIFilterViewController additionalInfo:info hasPoiAdditional:poiType textPoiType:[textPoiAdditionals objectForKey:poiType]])
                    {
                        counts[poiType.name] = @(counts[poiType.name].integerValue + 1);
                        accepted = YES;
                    }
                }
                if (accepted)
                    categoryCounts[category] = @(categoryCounts[category].integerValue + 1);
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf onPlacesCounted:placesCount counts:counts categoryCounts:categoryCounts additionalsMap:additionalsMap request:request];
        });
    });
}

+ (BOOL)additionalInfo:(MutableOrderedDictionary<NSString *, NSString *> *)info hasPoiAdditional:(OAPOIType *)poiType textPoiType:(OAPOIType *)textPoiType
{
    if (info[poiType.name])
        return YES;
    if (!textPoiType)
        return NO;

    NSString *value = info[textPoiType.name];
    if (value.length == 0)
        return NO;

    NSString *osmValue = [[poiType getOsmValue] trim].lowercaseString;
    for (NSString *item in [value componentsSeparatedByString:@";"])
    {
        if ([[item trim].lowercaseString isEqualToString:osmValue])
            return YES;
    }
    return NO;
}

- (void)onPlacesCounted:(NSInteger)placesCount
                 counts:(NSDictionary<NSString *, NSNumber *> *)counts
         categoryCounts:(NSDictionary<NSString *, NSNumber *> *)categoryCounts
         additionalsMap:(NSDictionary<NSString *, NSArray<OAPOIType *> *> *)additionalsMap
                request:(NSUInteger)request
{
    if (request != _placesCountRequest)
        return;

    if (placesCount == 0)
    {
        if (_placesCounts)
        {
            _placesCounts = nil;
            _categoryPlacesCounts = nil;
            [self updateTitleWithSubtitle:_filter.name];
            [self updateGroups];
            [self.tableView reloadData];
        }
        return;
    }

    _placesCounts = counts;
    _categoryPlacesCounts = categoryCounts;
    for (NSString *category in additionalsMap)
    {
        if (category.length == 0)
            continue;

        if ([self categoryPlacesCount:category] == 0 && [self poiAdditionalsWithPlaces:additionalsMap[category]].count == 0)
        {
            if (![_countCollapsedCategories containsObject:category] && ![_collapsedCategories containsObject:category])
            {
                [_collapsedCategories addObject:category];
                [_countCollapsedCategories addObject:category];
            }
        }
        else if ([_countCollapsedCategories containsObject:category])
        {
            [_countCollapsedCategories removeObject:category];
            [_collapsedCategories removeObject:category];
        }
    }
    if (![_countCollapsedCategories containsObject:kOtherCategories])
    {
        [_countCollapsedCategories addObject:kOtherCategories];
        if (![_collapsedCategories containsObject:kOtherCategories])
            [_collapsedCategories addObject:kOtherCategories];
    }

    NSString *places = [NSString stringWithFormat:OALocalizedString(@"ltr_or_rtl_combine_via_colon"), OALocalizedString(@"shared_string_places"), @(placesCount).stringValue];
    [self updateTitleWithSubtitle:[NSString stringWithFormat:@"%@ • %@", _filter.name, places]];
    [self updateGroups];
    [self.tableView reloadData];
}

- (NSInteger)placesCount:(OAPOIType *)poiType
{
    return _placesCounts[poiType.name].integerValue;
}

- (NSInteger)categoryPlacesCount:(NSString *)category
{
    return _categoryPlacesCounts[category].integerValue;
}

- (NSString *)selectedKeyName:(OAPOIType *)poiType
{
    return [[[poiType.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] stringByReplacingOccurrencesOfString:@" " withString:@":"] lowerCase];
}

- (NSArray<OAPOIType *> *)poiAdditionalsWithPlaces:(NSArray<OAPOIType *> *)poiAdditionals
{
    NSMutableArray<OAPOIType *> *withPlaces = [NSMutableArray array];
    for (OAPOIType *poiType in poiAdditionals)
    {
        if ([self placesCount:poiType] > 0 || [_selectedPoiAdditionals containsObject:[self selectedKeyName:poiType]])
            [withPlaces addObject:poiType];
    }
    return withPlaces;
}

- (void)setCount:(NSInteger)count forCell:(OASimpleTableViewCell *)cell
{
    UIStackView *stackView = cell.contentInsideStackView;
    UIView *badge = [stackView viewWithTag:kCountBadgeTag];
    if (!badge)
    {
        if (count <= 0)
            return;

        badge = [[UIView alloc] init];
        badge.tag = kCountBadgeTag;
        badge.backgroundColor = UIColor.systemGroupedBackgroundColor;
        badge.layer.cornerRadius = 11.;
        UILabel *label = [[UILabel alloc] init];
        label.translatesAutoresizingMaskIntoConstraints = NO;
        label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
        label.adjustsFontForContentSizeCategory = YES;
        label.textColor = UIColor.secondaryLabelColor;
        label.textAlignment = NSTextAlignmentCenter;
        [badge addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [label.leadingAnchor constraintEqualToAnchor:badge.leadingAnchor constant:8.],
            [label.trailingAnchor constraintEqualToAnchor:badge.trailingAnchor constant:-8.],
            [label.topAnchor constraintEqualToAnchor:badge.topAnchor constant:3.],
            [label.bottomAnchor constraintEqualToAnchor:badge.bottomAnchor constant:-3.],
            [badge.widthAnchor constraintGreaterThanOrEqualToConstant:24.]
        ]];
        [label setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [label setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
        [stackView insertArrangedSubview:badge atIndex:stackView.arrangedSubviews.count - 1];
        [stackView setCustomSpacing:8. afterView:badge];
    }
    ((UILabel *) badge.subviews.firstObject).text = @(count).stringValue;
    badge.hidden = count <= 0;
}

- (void)refreshList
{
    _placesCounts = nil;
    _categoryPlacesCounts = nil;
    [self updateTitleWithSubtitle:_filter.name];
    [self initListItems];
    [self updateGroups];
    [self.tableView reloadData];
    [self countPlaces];
}

- (void) initListItems
{
    NSDictionary<NSString *, OAPOIType *> *poiAdditionals = [_filter getPoiAdditionals];
    NSSet<NSString *> *excludedPoiAdditionalCategories = [self getExcludedPoiAdditionalCategories];
    NSArray<OAPOIType *> *otherAdditionalCategories = [OAPOIHelper sharedInstance].otherMapCategory.poiAdditionalsCategorized;
    if (poiAdditionals)
    {
        [self initPoiAdditionals:poiAdditionals.allValues excludedPoiAdditionalCategories:excludedPoiAdditionalCategories];
        [self initPoiAdditionals:otherAdditionalCategories excludedPoiAdditionalCategories:excludedPoiAdditionalCategories];
    }
}

- (void) initPoiAdditionals:(NSArray<OAPOIType *> *)poiAdditionals excludedPoiAdditionalCategories:(NSSet<NSString *> *)excludedPoiAdditionalCategories
{
    NSMutableSet<NSString *> *selectedCategories = [NSMutableSet set];
    NSMutableSet<NSString *> *topTrueOnlyCategories = [NSMutableSet set];
    NSMutableSet<NSString *> *topFalseOnlyCategories = [NSMutableSet set];
    for (OAPOIType *poiType in poiAdditionals)
    {
        NSString *category = poiType.poiAdditionalCategory;
        if (category)
        {
            [topTrueOnlyCategories addObject:category];
            [topFalseOnlyCategories addObject:category];
        }
    }
    for (OAPOIType *poiType in poiAdditionals)
    {
        NSString *category = poiType.poiAdditionalCategory;
        if (!category)
            category = @"";
        
        if (excludedPoiAdditionalCategories && [excludedPoiAdditionalCategories containsObject:category])
        {
            [topTrueOnlyCategories removeObject:category];
            [topFalseOnlyCategories removeObject:category];
            continue;
        }
        if (!poiType.top)
            [topTrueOnlyCategories removeObject:category];
        else
            [topFalseOnlyCategories removeObject:category];
        
        NSString *keyName = [[[poiType.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] stringByReplacingOccurrencesOfString:@" " withString:@":"] lowerCase];
        if ([_selectedPoiAdditionals containsObject:keyName])
            [selectedCategories addObject:category];
        
    }
    for (NSString *category in topTrueOnlyCategories)
    {
        if (![_showAllCategories containsObject:category])
            [_showAllCategories addObject:category];
    }
    for (NSString *category in topFalseOnlyCategories)
    {
        if (![_collapsedCategories containsObject:category] && ![_showAllCategories containsObject:category])
        {
            if (![selectedCategories containsObject:category])
                [_collapsedCategories addObject:category];
            
            [_showAllCategories addObject:category];
        }
    }
}

- (void) updateGroups
{
    OAPOIHelper *poiTypes = [OAPOIHelper sharedInstance];
    
    int __block groupId = -1;
    NSMutableDictionary<NSNumber *, NSMutableArray<OAPOIFilterListItem *> *> *groups = [NSMutableDictionary dictionary];
    
    NSDictionary<NSString *, OAPOIType *> *poiAdditionals = [_filter getPoiAdditionals];
    NSSet<NSString *> *excludedPoiAdditionalCategories = [self getExcludedPoiAdditionalCategories];
    NSArray<OAPOIType *> *otherAdditionalCategories = poiTypes.otherMapCategory.poiAdditionalsCategorized;
    
    if (![excludedPoiAdditionalCategories containsObject:@"opening_hours"])
    {
        groupId++;

        NSString *keyNameOpen = [[OALocalizedString(@"shared_string_is_open") stringByReplacingOccurrencesOfString:@" " withString:@"_"] lowerCase];

        NSMutableArray<OAPOIFilterListItem *> *items = [NSMutableArray array];
        
        [items addObject:[[OAPOIFilterListItem alloc] initWithType:SWITCH_ITEM icon:[UIImage imageNamed:ACImageNameIcWorkingTime] text:OALocalizedString(@"shared_string_is_open") groupIndex:groupId expandable:NO expanded:NO checked:[_selectedPoiAdditionals containsObject:keyNameOpen] category:nil keyName:keyNameOpen]];
        NSString *keyNameOpen24 = [[OALocalizedString(@"shared_string_is_open_24_7") stringByReplacingOccurrencesOfString:@" " withString:@"_"] lowerCase];
        
        [items addObject:[[OAPOIFilterListItem alloc] initWithType:SWITCH_ITEM icon:nil text:OALocalizedString(@"shared_string_is_open_24_7") groupIndex:groupId expandable:NO expanded:NO checked:[_selectedPoiAdditionals containsObject:keyNameOpen24] category:nil keyName:keyNameOpen24]];
        
        [groups setObject:items forKey:[NSNumber numberWithInt:groupId]];
    }
    if (poiAdditionals)
    {
        NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *additionalsMap = [NSMutableDictionary dictionary];
        [self extractPoiAdditionals:[poiAdditionals allValues] additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:NO];
        [self extractPoiAdditionals:otherAdditionalCategories additionalsMap:additionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:NO];
        // labels depend on all values of a category, not only on the visible ones
        NSMutableDictionary<NSString *, NSMutableArray<OAPOIType *> *> *allAdditionalsMap = [NSMutableDictionary dictionary];
        [self extractPoiAdditionals:[poiAdditionals allValues] additionalsMap:allAdditionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];
        [self extractPoiAdditionals:otherAdditionalCategories additionalsMap:allAdditionalsMap excludedPoiAdditionalCategories:excludedPoiAdditionalCategories extractAll:YES];
        
        if (additionalsMap.count > 0)
        {
            NSArray<NSString *> *keys = [additionalsMap.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString * _Nonnull s1, NSString * _Nonnull s2) {
                return [s1 localizedCaseInsensitiveCompare:s2];
            }];
            if (_placesCounts)
            {
                keys = [keys sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSString * _Nonnull c1, NSString * _Nonnull c2) {
                    return [@([self categoryPlacesCount:c2]) compare:@([self categoryPlacesCount:c1])];
                }];
                NSMutableArray<NSString *> *otherCategories = [NSMutableArray array];
                for (NSString *category in keys)
                {
                    NSArray<OAPOIType *> *all = allAdditionalsMap[category];
                    if ([self categoryPlacesCount:category] == 0 && (!all || [self poiAdditionalsWithPlaces:all].count == 0))
                        [otherCategories addObject:category];
                }
                if (otherCategories.count > 0)
                {
                    NSMutableArray<NSString *> *categories = [keys mutableCopy];
                    [categories removeObjectsInArray:otherCategories];
                    [categories addObject:kOtherCategories];
                    if (![_collapsedCategories containsObject:kOtherCategories])
                        [categories addObjectsFromArray:otherCategories];
                    keys = categories;
                }
            }
            NSComparator poiAdditionalsComparator = ^NSComparisonResult(OAPOIType * _Nonnull p1, OAPOIType * _Nonnull p2) {
                if (_placesCounts)
                {
                    NSComparisonResult compare = [@([self placesCount:p2]) compare:@([self placesCount:p1])];
                    if (compare != NSOrderedSame)
                        return compare;
                }
                if (p1.nameLocalized && p2.nameLocalized)
                    return [p1.nameLocalized localizedCaseInsensitiveCompare:p2.nameLocalized];
                else
                    return NSOrderedSame;
            };

            for (NSString *category in keys)
            {
                if ([category isEqualToString:kOtherCategories])
                {
                    groupId++;
                    UIImage *otherIcon = [OAUtilities getTintableImage:[UIImage imageNamed:ACImageNameIcCustomFolder]];
                    OAPOIFilterListItem *otherItem = [[OAPOIFilterListItem alloc] initWithType:GROUP_HEADER icon:otherIcon text:OALocalizedString(@"shared_string_other") groupIndex:groupId expandable:YES expanded:![_collapsedCategories containsObject:kOtherCategories] checked:NO category:kOtherCategories keyName:nil];
                    [groups setObject:[NSMutableArray arrayWithObject:otherItem] forKey:[NSNumber numberWithInt:groupId]];
                    continue;
                }
                NSMutableArray<OAPOIType *> *value = [additionalsMap objectForKey:category];
               
                NSString *categoryLocalizedName = [poiTypes getPhraseByName:category];
                BOOL expanded = ![_collapsedCategories containsObject:category];
                BOOL showAll = [_showAllCategories containsObject:category];
                
                NSString *categoryIconStr = [poiTypes getPoiAdditionalCategoryIcon:category];
                UIImage *categoryIcon = nil;
                if (categoryIconStr.length > 0)
                    categoryIcon = [OAUtilities getMxIcon:categoryIconStr];
                
                if (!categoryIcon)
                    categoryIcon = [OAUtilities getMxIcon:category];
                
                if (!categoryIcon) {
                    categoryIcon = [UIImage imageNamed:ACImageNameIcSearchFilter];
                }

                categoryIcon = [OAUtilities getTintableImage:categoryIcon];
                
                groupId++;
                NSMutableArray<OAPOIFilterListItem *> *items = [NSMutableArray array];

                NSArray<OAPOIType *> *allCategoryPoiAdditionals = allAdditionalsMap[category] ?: value;
                NSMutableArray<NSString *> *translations = [NSMutableArray array];
                NSMutableArray<NSString *> *osmValues = [NSMutableArray array];
                for (OAPOIType *poiType in allCategoryPoiAdditionals)
                {
                    [translations addObject:poiType.nameLocalized ?: @""];
                    [osmValues addObject:[poiType getOsmValue] ?: @""];
                }
                if ([PoiAdditionalLabels isSingleYes:osmValues])
                {
                    // a group of one "yes" value is a single switch
                    NSString *keyName = [[allCategoryPoiAdditionals.firstObject.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] lowerCase];
                    NSString *label = [PoiAdditionalLabels getSwitchLabel:translations.firstObject groupName:categoryLocalizedName];
                    OAPOIFilterListItem *switchItem = [[OAPOIFilterListItem alloc] initWithType:SWITCH_ITEM icon:categoryIcon text:label groupIndex:groupId expandable:NO expanded:NO checked:[_selectedPoiAdditionals containsObject:keyName] category:category keyName:keyName];
                    if (_placesCounts)
                        switchItem.count = [self categoryPlacesCount:category];
                    [items addObject:switchItem];
                    [groups setObject:items forKey:[NSNumber numberWithInt:groupId]];
                    continue;
                }
                NSArray<NSString *> *labels = [PoiAdditionalLabels getGroupLabels:translations osmValues:osmValues];
                NSMutableDictionary<NSString *, NSString *> *poiAdditionalLabels = [NSMutableDictionary dictionary];
                for (NSInteger i = 0; i < allCategoryPoiAdditionals.count; i++)
                    poiAdditionalLabels[allCategoryPoiAdditionals[i].name] = labels[i];

                OAPOIFilterListItem *headerItem = [[OAPOIFilterListItem alloc] initWithType:GROUP_HEADER icon:categoryIcon text:categoryLocalizedName groupIndex:groupId expandable:YES expanded:expanded checked:NO category:category keyName:nil];
                if (_placesCounts)
                    headerItem.count = [self categoryPlacesCount:category];
                [items addObject:headerItem];

                NSMutableArray<OAPOIType *> *categoryPoiAdditionals = value;
                BOOL hasMore = !showAll && categoryPoiAdditionals.count > 0;
                if (_placesCounts)
                {
                    NSArray<OAPOIType *> *sorted = [allCategoryPoiAdditionals sortedArrayUsingComparator:poiAdditionalsComparator];
                    BOOL showAllCounted = [_showAllCountedCategories containsObject:category];
                    NSMutableArray<OAPOIType *> *visible = [NSMutableArray array];
                    for (OAPOIType *poiType in sorted)
                    {
                        if (showAllCounted || [_selectedPoiAdditionals containsObject:[self selectedKeyName:poiType]]
                            || ([self placesCount:poiType] > 0 && visible.count < kMaxValuesWithPlaces))
                            [visible addObject:poiType];
                    }
                    if (visible.count == 0)
                        visible = [sorted mutableCopy];
                    categoryPoiAdditionals = expanded ? visible : [NSMutableArray array];
                    hasMore = expanded && visible.count < sorted.count;
                }
                [categoryPoiAdditionals sortUsingComparator:poiAdditionalsComparator];
                for (OAPOIType *poiType in categoryPoiAdditionals)
                {
                    NSString *keyName = [[poiType.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] lowerCase];

                    NSString *label = poiAdditionalLabels[poiType.name] ?: poiType.nameLocalized;
                    OAPOIFilterListItem *valueItem = [[OAPOIFilterListItem alloc] initWithType:SWITCH_ITEM icon:nil text:label groupIndex:groupId expandable:NO expanded:NO checked:[_selectedPoiAdditionals containsObject:keyName] category:category keyName:keyName];
                    if (_placesCounts)
                        valueItem.count = [self placesCount:poiType];
                    [items addObject:valueItem];
                }
                if (hasMore)
                {
                    [items addObject:[[OAPOIFilterListItem alloc] initWithType:BUTTON_ITEM icon:nil text:[OALocalizedString(@"shared_string_show_all") upperCase] groupIndex:groupId expandable:NO expanded:NO checked:NO category:category keyName:nil]];
                }

                [groups setObject:items forKey:[NSNumber numberWithInt:groupId]];
            }
        }
    }
    _groups = [NSDictionary dictionaryWithDictionary:groups];
}

- (void) toggleCheckbox:(OAPOIFilterListItem *)item checkBox:(UISwitch *)checkBox isChecked:(BOOL)isChecked
{
    if (checkBox)
        [checkBox setOn:isChecked animated:YES];
    
    item.checked = isChecked;
    if (item.checked)
        [_selectedPoiAdditionals addObject:item.keyName];
    else
        [_selectedPoiAdditionals removeObject:item.keyName];

    [self updateApplyButton];
}

- (void) toggleCheckbox:(UISwitch *)checkBox
{
    [self moveGestureDetected:nil];
    
    NSInteger section = checkBox.tag >> 10;
    NSInteger row = checkBox.tag & 0x3ff;
    OAPOIFilterListItem *item = [self getItem:[NSIndexPath indexPathForRow:row inSection:section]];
    if (item && item.type == SWITCH_ITEM)
    {
        item.checked = checkBox.on;
        if (item.checked)
            [_selectedPoiAdditionals addObject:item.keyName];
        else
            [_selectedPoiAdditionals removeObject:item.keyName];
    }
    
    [self updateApplyButton];
}

- (BOOL) hasChanges
{
    return ![_nameFilterText isEqualToString:_nameFilterTextOrig] || ![_selectedPoiAdditionals isEqualToSet:_selectedPoiAdditionalsOrig];
}

- (void) updateApplyButton
{
    _applyBarButton.enabled = [self hasChanges];
}

- (IBAction)applyButtonPress:(id)sender
{
    [self applyFilterFields];
    
    if (![_filter isStandardFilter])
    {
        [_filter setSavedFilterByName:_filter.filterByName];
        if ([_helper editPoiFilter:_filter])
        {
            if (!_delegate || [_delegate updateFilter:_filter nameFilter:@""])
                [self dismissViewController];
        }
    }
    else
    {
        if (!_delegate || [_delegate updateFilter:_filter nameFilter:[_nameFilterText trim]])
            [self dismissViewController];
    }
}

#pragma mark - UITableViewDataSource

- (OAPOIFilterListItem *) getItem:(NSIndexPath *)indexPath
{
    if (indexPath.section == 0)
        return nil;

    NSIndexPath *indexPath_ = indexPath.section > 0 ? [NSIndexPath indexPathForRow:indexPath.row inSection:indexPath.section - 1] : indexPath;
    if (indexPath_.section < 0 || indexPath_.section > _groups.count - 1)
        return nil;
    
    NSMutableArray<OAPOIFilterListItem *> *items = [_groups objectForKey:[NSNumber numberWithInteger:indexPath_.section]];
    
    if (!items || indexPath_.row < 0 || indexPath_.row > items.count - 1)
        return nil;
    
    return items[indexPath_.row];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 18.;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return section == _groups.count ? 18. : 0.001;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
    OAPOIFilterListItem *item = [self getItem:indexPath];
    if (item && item.type == BUTTON_ITEM)
        return 51.0;
    else
        return UITableViewAutomaticDimension;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return MAX(1, _groups.count + 1);
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == 0)
        return 1;

    NSMutableArray<OAPOIFilterListItem *> *items = [_groups objectForKey:[NSNumber numberWithInteger:section - 1]];
    if (items)
        return items.count;
    else
        return 0;
}

-(UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section == 0 && indexPath.row == 0)
    {
        OAInputTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OAInputTableViewCell getCellIdentifier]];
        if (!cell)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAInputTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAInputTableViewCell *) nib[0];
            [cell titleVisibility:NO];
            [cell clearButtonVisibility:NO];
            cell.inputField.textAlignment = NSTextAlignmentNatural;
            cell.inputField.placeholder = OALocalizedString(@"filter_poi_hint");
            cell.leftIconView.image = [UIImage templateImageNamed:ACImageNameSearchIcon];
            cell.leftIconView.tintColor = UIColor.secondaryLabelColor;
            cell.leftIconView.contentMode = UIViewContentModeCenter;
        }
        if (cell)
        {
            cell.inputField.text = _nameFilterText;
            [cell.inputField removeTarget:self action:NULL forControlEvents:UIControlEventEditingChanged];
            [cell.inputField addTarget:self action:@selector(filterTextChanged:) forControlEvents:UIControlEventEditingChanged];
        }
        return cell;
    }

    OAPOIFilterListItem *item = [self getItem:indexPath];
    if (!item)
        return nil;
    
    switch (item.type)
    {
        case GROUP_HEADER:
        {
            OARightIconTableViewCell* cell;
            cell = (OARightIconTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OARightIconTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OARightIconTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OARightIconTableViewCell *)[nib objectAtIndex:0];
                cell.leftIconView.tintColor = UIColor.secondaryLabelColor;
                [cell descriptionVisibility:NO];
            }
            
            if (cell)
            {
                if (item.icon)
                {
                    cell.leftIconView.image = item.icon;
                    [cell leftIconVisibility:YES];
                }
                else
                {
                    cell.leftIconView.image = nil;
                    [cell leftIconVisibility:NO];
                }
                [cell.titleLabel setText:item.text];
                if (item.expandable)
                {
                    cell.rightIconView.image = [UIImage imageNamed:!item.expanded ? ACImageNameIcArrowOpen : ACImageNameIcArrowClose];
                    cell.rightIconView.tintColor = UIColor.secondaryLabelColor;
                    [cell rightIconVisibility:YES];
                }
                else
                {
                    [cell rightIconVisibility:NO];
                }
                [self setCount:item.count forCell:cell];
            }
            return cell;
        }
        case SWITCH_ITEM:
        {
            OASwitchTableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:[OASwitchTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASwitchTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OASwitchTableViewCell *) nib[0];
                cell.leftIconView.tintColor = UIColor.secondaryLabelColor;
                [cell descriptionVisibility:NO];
            }
            if (cell)
            {
                [cell.switchView removeTarget:self action:@selector(toggleCheckbox:) forControlEvents:UIControlEventValueChanged];
                cell.switchView.tag = (indexPath.section << 10) + indexPath.row;
                [cell.switchView removeTarget:nil action:NULL forControlEvents:UIControlEventValueChanged];
                [cell.switchView addTarget:self action:@selector(toggleCheckbox:) forControlEvents:UIControlEventValueChanged];

                if (item.icon)
                {
                    cell.leftIconView.image = item.icon;
                    cell.leftIconView.hidden = NO;
                    cell.separatorInset = UIEdgeInsetsMake(0., 70., 0., 0.);
                }
                else
                {
                    cell.leftIconView.image = nil;
                    cell.leftIconView.hidden = YES;
                    cell.separatorInset = UIEdgeInsetsMake(0., 20., 0., 0.);
                }
                cell.titleLabel.text = item.text;
                cell.switchView.on = item.checked;
                [self setCount:item.count forCell:cell];
            }
            return cell;
        }
        case BUTTON_ITEM:
        {
            OASimpleTableViewCell* cell;
            cell = (OASimpleTableViewCell *)[tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell getCellIdentifier]];
            if (cell == nil)
            {
                NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell getCellIdentifier] owner:self options:nil];
                cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
                cell.leftIconView.tintColor = UIColor.secondaryLabelColor;
                [cell descriptionVisibility:NO];
            }
            if (cell)
            {
                if (item.icon)
                {
                    cell.leftIconView.image = item.icon;
                    cell.leftIconView.contentMode = UIViewContentModeCenter;
                    [cell leftIconVisibility:YES];
                }
                else
                {
                    cell.leftIconView.image = nil;
                    [cell leftIconVisibility:NO];
                }
                [cell.titleLabel setText:item.text];
                cell.titleLabel.textColor = [UIColor colorNamed:ACColorNameTextColorActive];
            }
            return cell;
        }
        default:
            return nil;
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];

    if (indexPath.section == 0 && indexPath.row == 0)
    {
        OAInputTableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
        if (cell)
            [cell.inputField becomeFirstResponder];
        return;
    }

    [self moveGestureDetected:nil];
    
    OAPOIFilterListItem *item = [self getItem:indexPath];
    if (!item)
        return;
    
    switch (item.type)
    {
        case GROUP_HEADER:
        {
            if (item.category)
            {
                if ([_collapsedCategories containsObject:item.category])
                    [_collapsedCategories removeObject:item.category];
                else
                    [_collapsedCategories addObject:item.category];
                
                [self updateGroups];
                [tableView reloadData];
            }
            break;
        }
        case SWITCH_ITEM:
        {
            OASwitchTableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
            if (cell)
            {
                UISwitch *switchView = cell.switchView;
                [self toggleCheckbox:item checkBox:switchView isChecked:!switchView.on];
            }
            break;
        }
        case BUTTON_ITEM:
        {
            if (item.category)
            {
                if (_placesCounts)
                    [_showAllCountedCategories addObject:item.category];
                else
                    [_showAllCategories addObject:item.category];
                [self updateGroups];
                [tableView reloadData];
            }
            break;
        }
        default:
            break;
    }
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
    return YES;
}

@end
