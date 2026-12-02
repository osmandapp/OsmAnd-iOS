//
//  OAQuickSearchViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 28/01/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAQuickSearchViewController.h"
#import "OASharedSearchUICore.h"
#import <CoreLocation/CoreLocation.h>
#import "OsmAndApp.h"
#import "OAMapLayers.h"
#import "OAPOILayer.h"
#import "OAResultMatcher.h"
#import "OAPOI.h"
#import "OALocationServices.h"
#import "OAObservable.h"
#import "OAPOIType.h"
#import "OAPOICategory.h"
#import "OAPOIFilter.h"
#import "OAPOIHelper.h"
#import "OAAutoObserverProxy.h"
#import "OAUtilities.h"
#import "OAFavoriteItem.h"
#import "OAFavoriteGroup.h"
#import "OAHistoryItem.h"
#import "OAHistoryHelper.h"
#import "OAPOIHistoryType.h"
#import "OAAddressTableViewController.h"
#import "OACategoriesTableViewController.h"
#import "OACustomPOIViewController.h"
#import "OAPOIFiltersHelper.h"
#import "OAPOIUIFilter.h"
#import "OAPOIFilterViewController.h"
#import "OAQuickSearchListItem.h"
#import "OAQuickSearchMoreListItem.h"
#import "OAQuickSearchButtonListItem.h"
#import "OAQuickSearchHeaderListItem.h"
#import "OAQuickSearchEmptyResultListItem.h"
#import "OAPointDescription.h"
#import "OATargetPointsHelper.h"
#import "OAOsmAndFormatter.h"
#import "OASearchUICore.h"
#import "OASearchCoreFactory.h"
#import "OAQuickSearchHelper.h"
#import "OASearchWord.h"
#import "OASearchPhrase.h"
#import "OASearchResult.h"
#import "OASearchSettings.h"
#import "OAQuickSearchTableController.h"
#import "OASearchToolbarViewController.h"
#import "OADeleteCustomFiltersViewController.h"
#import "OARearrangeCustomFiltersViewController.h"
#import "QuadRect.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OADefaultFavorite.h"
#import "OANativeUtilities.h"
#import "OAQuickSearchCoordinatesViewController.h"
#import "GeneratedAssetSymbols.h"
#import "Localization.h"
#import "OsmAnd_Maps-Swift.h"

#include <OsmAndCore/Utilities.h>
#include <OsmAndCore/IFavoriteLocation.h>

#define kMaxTypeRows 5
#define kInitialSearchToolbarHeight 44.0
#define kBarActionViewHeight 44.0
#define kTabsHeight 40.0
#define kBottomViewHeight 57.0
#define kCancelButtonY 5.0
#define kLeftImageButtonY -2.0

static NSString *topIndexBrandPrefix = @"top_index_brand";

typedef NS_ENUM(NSInteger, QuickSearchTab)
{
    HISTORY = 0,
    CATEGORIES,
    ADDRESS,
};

typedef void(^OASearchStartedCallback)(OASearchPhrase *phrase);
typedef void(^OAPublishCallback)(OASearchResultCollection *res, BOOL append);
typedef BOOL(^OASearchFinishedCallback)(OASearchPhrase *phrase);


@interface OAQuickSearchViewController () <OAQuickSearchTableDelegate, UITextFieldDelegate, UIPageViewControllerDataSource, OACategoryTableDelegate, ExploreViewControllerDelegate, UIGestureRecognizerDelegate, UIPageViewControllerDelegate, OAPOIFilterViewDelegate, OASearchToolbarViewControllerProtocol, OAAddressTableDelegate, OAPOIFiltersRemoveDelegate>

@property (weak, nonatomic) IBOutlet UIView *topView;
@property (weak, nonatomic) IBOutlet UITableView *tableView;
@property (weak, nonatomic) IBOutlet UIButton *leftImageButton;
@property (weak, nonatomic) IBOutlet UITextField *textField;
@property (weak, nonatomic) IBOutlet UIButton *btnCancel;

@property (weak, nonatomic) IBOutlet UIView *searchNearCenterView;
@property (weak, nonatomic) IBOutlet UILabel *lbSearchNearCenter;
@property (weak, nonatomic) IBOutlet UIButton *btnMyLocation;

@property (weak, nonatomic) IBOutlet UIView *barActionView;
@property (weak, nonatomic) IBOutlet UIButton *barActionLeftImageButton;
@property (weak, nonatomic) IBOutlet UIImageView *barActionImageView;
@property (weak, nonatomic) IBOutlet UIButton *barActionTextButton;
@property (weak, nonatomic) IBOutlet UIButton *barActionImageButton;

@property (weak, nonatomic) IBOutlet UIView *bottomView;
@property (weak, nonatomic) IBOutlet UIButton *bottomTextBtn;
@property (weak, nonatomic) IBOutlet UIButton *bottomImageBtn;

@property (weak, nonatomic) IBOutlet UISegmentedControl *tabs;

@property CGFloat azimuthDirection;
@property NSTimeInterval lastUpdate;

@property (strong, nonatomic) dispatch_queue_t searchDispatchQueue;
@property (strong, nonatomic) dispatch_queue_t updateDispatchQueue;

@property (nonatomic) BOOL paused;
@property (nonatomic) BOOL foundPartialLocation;
@property (nonatomic) BOOL interruptedSearch;
@property (nonatomic) BOOL searching;
@property (nonatomic) BOOL cancelPrev;
@property (nonatomic) BOOL runSearchFirstTime;
@property (nonatomic) BOOL poiFilterApplied;
@property (nonatomic) BOOL addressSearch;
@property (nonatomic) BOOL citiesLoaded;
@property (nonatomic) BOOL modalInput;
@property (nonatomic) QuadRect *citySearchedRect;
@property (nonatomic) CLLocation *storedOriginalLocation;

@property (nonatomic) OAQuickSearchHelper *searchHelper;
@property (nonatomic) OASearchUICore *searchUICore;
@property (nonatomic) CLLocationCoordinate2D searchLocation;


@end

@implementation OAQuickSearchViewController
{
    UIPanGestureRecognizer *_tblMove;
    UITapGestureRecognizer *_dismissEditingTap;

    UIImageView *_leftImgView;
    UIActivityIndicatorView *_activityIndicatorView;

    OAQuickSearchTableController *_tableController;

    UIPageViewController *_pageController;
    OAAddressTableViewController *_addressViewController;
    OACategoriesTableViewController *_categoriesViewController;
    ExploreViewController *_exploreViewController;

    OASearchToolbarViewController *_searchToolbarViewController;
    BOOL _clearsPoiFiltersOnToolbarClose;

    BarActionType _barActionType;

    BOOL _historyEditing;

    BOOL _bottomViewVisible;

    NSOperationQueue *_resultPreparationQueue;
    NSUInteger _resultPresentationGeneration;
    BOOL _preparingResults;
    BOOL _pendingMoreButton;
    BOOL _pendingEmptyResult;
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        [self commonInit];
    }
    return self;
}

- (void)commonInit
{
    _searchQuery = @"";
    _searchType = OAQuickSearchType::REGULAR;
    _runSearchFirstTime = YES;
    _resultPreparationQueue = [[NSOperationQueue alloc] init];
    _resultPreparationQueue.maxConcurrentOperationCount = 1;
    _resultPreparationQueue.qualityOfService = NSQualityOfServiceUserInitiated;
}

-(void)applyLocalization
{
    [_btnCancel setTitle:OALocalizedString(@"shared_string_hide") forState:UIControlStateNormal];
    [_bottomTextBtn setTitle:OALocalizedString(@"shared_string_save") forState:UIControlStateNormal];
}

- (void)registerObservers
{
    OsmAndAppInstance app = [OsmAndApp instance];
    [self addObserver:[[OAAutoObserverProxy alloc] initWith:self
                                                withHandler:@selector(updateDistanceAndDirection)
                                                 andObserve:app.locationServices.updateLocationObserver]];
    [self addObserver:[[OAAutoObserverProxy alloc] initWith:self
                                                withHandler:@selector(updateDistanceAndDirection)
                                                 andObserve:app.locationServices.updateHeadingObserver]];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    _dismissEditingTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dismissTextEditing:)];
    _dismissEditingTap.cancelsTouchesInView = NO;
    _dismissEditingTap.delegate = self;
    [self.view addGestureRecognizer:_dismissEditingTap];
    self.tableView.separatorColor = [SeparatorAppearance color];

    self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _tableController = [[OAQuickSearchTableController alloc] initWithTableView:self.tableView];
    _tableController.delegate = self;
    _tableController.searchType = self.searchType;
    if (_searchNearMapCenter)
        [_tableController setMapCenterCoordinate:_searchLocation];
    else
        [_tableController resetMapCenterSearch];

    // drop shadow
    [_bottomView.layer setShadowColor:[UIColor blackColor].CGColor];
    [_bottomView.layer setShadowOpacity:0.3];
    [_bottomView.layer setShadowRadius:3.0];
    [_bottomView.layer setShadowOffset:CGSizeMake(0.0, 0.0)];

    _bottomView.hidden = YES;

    _pageController = [[UIPageViewController alloc] initWithTransitionStyle:UIPageViewControllerTransitionStyleScroll navigationOrientation:UIPageViewControllerNavigationOrientationHorizontal options:nil];
    _pageController.dataSource = self;
    _pageController.delegate = self;
    _pageController.view.frame = _tableView.frame;
    _pageController.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    _addressViewController = [[OAAddressTableViewController alloc] initWithFrame:_pageController.view.bounds];
    _addressViewController.delegate = self;
    _addressViewController.tableDelegate = self;
    _addressViewController.searchType = self.searchType;
    if (_searchNearMapCenter)
        [_addressViewController setMapCenterCoordinate:_searchLocation];
    else
        [_addressViewController resetMapCenterSearch];

    _categoriesViewController = [[OACategoriesTableViewController alloc] initWithFrame:_pageController.view.bounds];
    _categoriesViewController.delegate = self;
    _categoriesViewController.tableDelegate = self;
    _categoriesViewController.searchType = self.searchType;
    if (_searchNearMapCenter)
        [_categoriesViewController setMapCenterCoordinate:_searchLocation];
    else
        [_categoriesViewController resetMapCenterSearch];

    _exploreViewController = [[ExploreViewController alloc] init];
    _exploreViewController.delegate = self;
    _exploreViewController.searchLocation = _searchLocation;
    _exploreViewController.searchNearMapCenter = _searchNearMapCenter;
    _exploreViewController.hidesTracksInHistory = self.searchType != OAQuickSearchType::REGULAR;

    [_pageController setViewControllers:@[_exploreViewController] direction:UIPageViewControllerNavigationDirectionForward animated:NO completion:nil];

    [_tabs setTitle:OALocalizedString(@"shared_string_explore") forSegmentAtIndex:0];
    [_tabs setTitle:OALocalizedString(@"search_categories") forSegmentAtIndex:1];
    [_tabs setTitle:OALocalizedString(@"shared_string_address") forSegmentAtIndex:2];
    [_tabs setTitleTextAttributes:@{ NSFontAttributeName : [UIFont scaledSystemFontOfSize:14.] } forState:UIControlStateNormal];
    [_tabs setTitleTextAttributes:@{ NSFontAttributeName : [UIFont scaledSystemFontOfSize:14.] } forState:UIControlStateSelected];

    _tblMove = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                       action:@selector(moveGestureDetected:)];
    _tblMove.delegate = self;

    _textField.leftView = [[UIView alloc] initWithFrame:CGRectMake(4.0, 0.0, 24.0, _textField.bounds.size.height)];
    _textField.leftViewMode = UITextFieldViewModeAlways;

    _activityIndicatorView = [[UIActivityIndicatorView alloc] initWithFrame:_textField.leftView.frame];
    _activityIndicatorView.activityIndicatorViewStyle = UIActivityIndicatorViewStyleMedium;

    _leftImgView = [[UIImageView alloc] initWithImage:[UIImage imageNamed:ACImageNameSearchIcon]];
    _leftImgView.contentMode = UIViewContentModeCenter;
    _leftImgView.frame = _textField.leftView.frame;

    [_textField.leftView addSubview:_leftImgView];
    [_textField.leftView addSubview:_activityIndicatorView];

    [self setTabIndex:_tabIndex];
    [self setupSearch];
    [self updateHint];

    [self showSearchIcon];
    [self updateSearchNearMapCenterLabel];
    [self showTabs];
    if ([_textField isDirectionRTL])
        _textField.textAlignment = NSTextAlignmentRight;
}

-(void)viewWillAppear:(BOOL)animated
{
    self.paused = NO;

    [self setupView];

    [self registerForKeyboardNotifications];

    [super viewWillAppear:animated];

    if ([self getResultCollection])
    {
        [self updateSearchResult:[self getResultCollection] append:false];
        if (self.interruptedSearch || [self isSearchMoreAvailable:[self.searchUICore getPhrase]])
            [self addMoreButton];
    }
    if ([self.searchQuery length] > 0)
        [self updateTextField:_searchQuery];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];

    [self showSearchIcon];
    [self.textField becomeFirstResponder];
}

-(void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];

    self.paused = YES;
    [self cancelResultPreparation];

    [self unregisterKeyboardNotifications];

    [[OARootViewController instance].keyCommandUpdateObserver handleObservedEventFrom:nil withKey:kCommandSearchScreenClose];
}

-(void)viewWillLayoutSubviews
{
    [super viewWillLayoutSubviews];
    [self updateNavbar];
}

- (void) setupSearch
{
    // Setup search core
    NSString *locale = [OAAppSettings sharedManager].settingPrefMapLanguage.get;
    BOOL transliterate = [OAAppSettings sharedManager].settingMapLanguageTranslit.get;
    self.searchHelper = [OAQuickSearchHelper instance];
    self.searchUICore = [self.searchHelper getCore];

    [self stopAddressSearch];
    [self setResultCollection:nil];
    if (self.searchQuery.length == 0)
        [self.searchUICore resetPhrase];

    OASearchSettings *settings = [[self.searchUICore getSearchSettings] setOriginalLocation:[[CLLocation alloc] initWithLatitude:_searchLocation.latitude longitude:_searchLocation.longitude]];
    settings = [settings setLang:locale ? locale : @"" transliterateIfMissing:transliterate];
    [self.searchUICore updateSettings:settings];

    __weak OAQuickSearchViewController *weakSelf = self;
    self.searchUICore.onSearchStart = ^void() {
        weakSelf.cancelPrev = false;
    };
    self.searchUICore.onResultsComplete = ^void() {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.searching = false;
            if (!weakSelf.paused)
            {
                if ([weakSelf.searchUICore isSearchMoreAvailable:[weakSelf.searchUICore getPhrase]])
                    [weakSelf addMoreButton];

                [weakSelf updateBarActionView];
                [weakSelf showSearchIcon];
            }
        });
    };
}

- (void)setupBarActionView:(BarActionType)type title:(NSString *)title
{
    switch (type)
    {
        case BarActionSelectTarget:
        {
            _barActionLeftImageButton.hidden = YES;
            UIImage *mapImage = [UIImage imageNamed:ACImageNameIcCustomLocationMarker];
            _barActionImageView.image = mapImage;
            _barActionImageView.hidden = NO;

            OASearchWord *word = [[self.searchUICore getPhrase] getLastSelectedWord];
            [UIView performWithoutAnimation:^{
                if (title)
                {
                    [_barActionTextButton setTitle:title forState:UIControlStateNormal];
                }
                else if (self.textField.text.length > 0)
                {
                    if (word && word.result)
                        [_barActionTextButton setTitle:[NSString stringWithFormat:@"%@ %@", OALocalizedString(@"shared_string_select"), word.result.localeName] forState:UIControlStateNormal];
                    else
                        [_barActionTextButton setTitle:OALocalizedString(@"shared_string_select") forState:UIControlStateNormal];
                }
                else
                {
                    [_barActionTextButton setTitle:OALocalizedString(@"shared_string_select") forState:UIControlStateNormal];
                }

                [_barActionTextButton layoutIfNeeded];
            }];
            _barActionTextButton.hidden = NO;
            _barActionTextButton.userInteractionEnabled = YES;
            _barActionImageButton.hidden = YES;

            break;
        }
        case BarActionShowOnMap:
        {
            _barActionLeftImageButton.hidden = YES;
            UIImage *mapImage = [UIImage templateImageNamed:ACImageNameIcCustomMap];
            _barActionImageView.image = mapImage;
            _barActionImageView.hidden = NO;

            OASearchWord *word = [[self.searchUICore getPhrase] getLastSelectedWord];
            [UIView performWithoutAnimation:^{
                if (title)
                {
                    [_barActionTextButton setTitle:title forState:UIControlStateNormal];
                }
                else if (self.textField.text.length > 0)
                {
                    if (word && word.result)
                        [_barActionTextButton setTitle:[NSString stringWithFormat:OALocalizedString(@"show_something_on_map"), word.result.localeName] forState:UIControlStateNormal];
                    else
                        [_barActionTextButton setTitle:OALocalizedString(@"shared_string_show_on_map") forState:UIControlStateNormal];
                }
                else
                {
                    [_barActionTextButton setTitle:OALocalizedString(@"shared_string_show_on_map") forState:UIControlStateNormal];
                }

                [_barActionTextButton layoutIfNeeded];
            }];
            _barActionTextButton.hidden = NO;
            _barActionTextButton.userInteractionEnabled = YES;


            [_barActionImageButton setImage:[UIImage imageNamed:ACImageNameIcSearchFilter] forState:UIControlStateNormal];
            BOOL filterButtonVisible = word && word.getType == EOAObjectTypePoiType;
            _barActionImageButton.hidden = !filterButtonVisible;

            break;
        }

        case BarActionEditHistory:
        {
            _barActionImageView.hidden = YES;
            [_barActionLeftImageButton setImage:[UIImage imageNamed:ACImageNameIcClose] forState:UIControlStateNormal];
            _barActionLeftImageButton.hidden = NO;

            [UIView performWithoutAnimation:^{
                [_barActionTextButton setTitle:title forState:UIControlStateNormal];
                [_barActionTextButton layoutIfNeeded];
            }];
            _barActionTextButton.hidden = NO;
            _barActionTextButton.userInteractionEnabled = NO;

            [_barActionImageButton setImage:[UIImage imageNamed:ACImageNameIconRemove] forState:UIControlStateNormal];
            _barActionImageButton.hidden = NO;

            break;
        }
        default:
            break;
    }
    _barActionType = type;
    if (self.isViewLoaded)
	    [self.view setNeedsLayout];
}

- (void)updateTabsVisibility:(BOOL)show
{
    if (show && ![self tabsVisible])
        [self showTabs];
    else if (!show && [self tabsVisible])
        [self hideTabs];

    [self updateBarActionView];
}

- (BOOL)tabsVisible
{
    return _pageController.parentViewController != nil;
}

- (void)showTabs
{
    [self addChildViewController:_pageController];
    [self.view addSubview:_pageController.view];
    _pageController.view.frame = _tableView.frame;
    _tabs.hidden = NO;
    _tableView.hidden = YES;
    [_pageController didMoveToParentViewController:self];
}

- (void)hideTabs
{
    _tabs.hidden = YES;
    _tableView.hidden = NO;
    [_pageController.view removeFromSuperview];
    [_pageController removeFromParentViewController];
}

- (IBAction)tabChanged:(id)sender
{
    [self moveGestureDetected:nil];
    switch (_tabs.selectedSegmentIndex)
    {
        case 0:
        {
            [_pageController setViewControllers:@[_exploreViewController] direction:UIPageViewControllerNavigationDirectionReverse animated:YES completion:nil];
            break;
        }
        case 1:
        {
            [self.searchHelper refreshCustomPoiFilters];
            [_pageController setViewControllers:@[_categoriesViewController] direction: (_pageController.viewControllers[0] == _exploreViewController ? UIPageViewControllerNavigationDirectionForward : UIPageViewControllerNavigationDirectionReverse) animated:YES completion:nil];
            break;
        }
        case 2:
        {
            [_pageController setViewControllers:@[_addressViewController] direction:UIPageViewControllerNavigationDirectionForward animated:YES completion:nil];
            break;
        }
    }
    [self processTabChange];
}

- (void) processTabChange
{
    self.addressSearch = _tabs.selectedSegmentIndex == 2;
    [self updateHint];
    if (!(self.addressSearch && !self.citiesLoaded))
        [self restoreSearch];
}

- (IBAction)leftImgButtonPress:(id)sender
{
    [self restoreInputLayout];
    [self resetSearch];
    if (self.addressSearch && [self tabsVisible])
        [self reloadCities];
}

- (IBAction)barActionTextButtonPress:(id)sender
{
    switch (_barActionType)
    {
        case BarActionSelectTarget:
        case BarActionShowOnMap:
        {
            OASearchPhrase *searchPhrase = [self.searchUICore getPhrase];
            if ([searchPhrase isNoSelectedType] || [searchPhrase isLastWord:EOAObjectTypePoiType])
            {
                OAPOIUIFilter *filter;
                if ([searchPhrase isNoSelectedType])
                {
                    OAPOIBaseType *unselectedPoiType = [self.searchUICore getUnselectedPoiType];
                    if (unselectedPoiType)
                    {
                        filter = [[OAPOIUIFilter alloc] initWithBasePoiType:unselectedPoiType idSuffix:@""];
                        NSString *customName = [self.searchUICore getCustomNameFilter];
                        if (customName.length > 0)
                            [filter setFilterByName:customName];
                    }
                    else
                    {
                        filter = [[OAPOIFiltersHelper sharedInstance] getSearchByNamePOIFilter];
                        NSString * searchWord = [searchPhrase getUnknownWordToSearch];
                        if (searchWord != nil && searchWord.length > 0)
                        {
                            [filter setFilterByName:searchWord];
                            [filter clearCurrentResults];
                        }
                    }
                }
                else if ([[searchPhrase getLastSelectedWord].result.object isKindOfClass:[OAPOIBaseType class]])
                {
                    if ([searchPhrase isNoSelectedType])
                    {
                        filter = [[OAPOIUIFilter alloc] initWithBasePoiType:nil idSuffix:@""];
                    }
                    else
                    {
                        OAPOIBaseType *abstractPoiType = (OAPOIBaseType *) [searchPhrase getLastSelectedWord].result.object;
                        filter = [[OAPOIUIFilter alloc] initWithBasePoiType:abstractPoiType idSuffix:@""];
                    }
                    if ([searchPhrase getFirstUnknownSearchWord].length > 0)
                        [filter setFilterByName:[searchPhrase getFirstUnknownSearchWord]];
                }
                else if ([[searchPhrase getLastSelectedWord].result.object isKindOfClass:[OATopIndexFilter class]])
                {
                    OATopIndexFilter *topIndexFilter = (OATopIndexFilter *) [searchPhrase getLastSelectedWord].result.object;
                    filter = [self createPOIUIFilterWithTopIndexFilter:topIndexFilter];
                    if (filter)
                    {
                        [filter setFilterByName:[topIndexFilter getValue]];
                        [filter setFilterByKey:[topIndexFilter getTag]];
                    }
                    else
                    {
                        return;
                    }
                }
                else
                {
                    filter = (OAPOIUIFilter *) [searchPhrase getLastSelectedWord].result.object;
                }
                if (filter)
                    [[OAPOIFiltersHelper sharedInstance] replaceSelectedPoiFilters:filter];

                OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
                [mapVC updatePoiLayer];
                [self showToolbar:filter];
                [self dismissViewControllerAnimated:YES completion:nil];
            }
            else if ([searchPhrase isLastWord:EOAObjectTypeFavoriteGroup])
            {
                OAFavoriteGroup *group = (OAFavoriteGroup *)[searchPhrase getLastSelectedWord].result.object;
                if (group.points.count == 0)
                    return;
                CLLocationCoordinate2D topLeft = CLLocationCoordinate2DMake(-90, 180);
                CLLocationCoordinate2D bottomRight = CLLocationCoordinate2DMake(90, -180);
                for (OAFavoriteItem *point in group.points)
                {
                    const auto location = point.favorite->getLatLon();
                    topLeft.latitude = MAX(topLeft.latitude, location.latitude);
                    topLeft.longitude = MIN(topLeft.longitude, location.longitude);
                    bottomRight.latitude = MIN(bottomRight.latitude, location.latitude);
                    bottomRight.longitude = MAX(bottomRight.longitude, location.longitude);
                }
                OAMapPanelViewController *map = OARootViewController.instance.mapPanel;
                [self dismissViewControllerAnimated:YES completion:^{
                    [map displayAreaOnMap:topLeft bottomRight:bottomRight maxZoom:PREFERRED_FAVORITE_ZOOM
                               screenBBox:map.view.bounds.size bottomInset:0 leftInset:0 topInset:0];
                }];
            }
            else
            {
                OASearchWord *word = [searchPhrase getLastSelectedWord];
                if (word && [word getLocation])
                {
                    OASearchResult *searchResult = word.result;
                    [_tableController showOnMap:searchResult searchType:self.searchType delegate:self];
                }
            }
            break;
        }
        default:
            break;
    }
}

- (IBAction)barActionLeftImgButtonPress:(id)sender
{
    switch (_barActionType)
    {
        case BarActionEditHistory:
            [self finishHistoryEditing];
            break;

        default:
            break;
    }
}

- (IBAction)barActionImgButtonPress:(id)sender
{
    switch (_barActionType)
    {
        case BarActionShowOnMap:
        {
            OASearchPhrase *searchPhrase = [self.searchUICore getPhrase];
            if ([searchPhrase isLastWord:EOAObjectTypePoiType])
            {
                NSString *filterByName = [[searchPhrase getUnknownSearchPhrase] trim];
                NSObject *object = [searchPhrase getLastSelectedWord].result.object;
                if ([object isKindOfClass:[OAPOIUIFilter class]])
                {
                    OAPOIUIFilter *model = (OAPOIUIFilter *) object;
                    if (model.savedFilterByName.length > 0)
                        [model setFilterByName:model.savedFilterByName];

                    OAPOIFilterViewController *filterViewController = [[OAPOIFilterViewController alloc] initWithFilter:model filterByName:filterByName];
                    filterViewController.delegate = self;
                    [self.navigationController pushViewController:filterViewController animated:YES];
                }
                else if ([object isKindOfClass:[OAPOIBaseType class]])
                {
                    OAPOIBaseType *abstractPoiType = (OAPOIBaseType *)object;
                    OAPOIUIFilter *custom = [[OAPOIFiltersHelper sharedInstance] getFilterById:[STD_PREFIX stringByAppendingString:abstractPoiType.name]];
                    if (custom)
                    {
                        [custom setFilterByName:nil];
                        [custom clearFilter];
                        [custom updateTypesToAccept:abstractPoiType];

                        OAPOIFilterViewController *filterViewController = [[OAPOIFilterViewController alloc] initWithFilter:custom filterByName:filterByName];
                        filterViewController.delegate = self;
                        [self.navigationController pushViewController:filterViewController animated:YES];
                    }
                }
                else if ([object isKindOfClass:[OATopIndexFilter class]])
                {
                    OATopIndexFilter *topIndexFilter = (OATopIndexFilter *)object;
                    OAPOIUIFilter *custom = [self createPOIUIFilterWithTopIndexFilter:topIndexFilter];
                    if (custom)
                    {
                        OAPOIFilterViewController *filterViewController = [[OAPOIFilterViewController alloc] initWithFilter:custom filterByName:[topIndexFilter getValue]];
                        filterViewController.delegate = self;
                        [self.navigationController pushViewController:filterViewController animated:YES];
                    }
                }
            }
            break;
        }
        default:
            break;
    }
}

- (IBAction)bottomTextButtonPress:(id)sender
{
    OAPOIUIFilter *customFilter = [[OAPOIFiltersHelper sharedInstance] getCustomPOIFilter];
    if (customFilter)
        [self presentViewController:[self createSaveFilterDialog:customFilter customSaveAction:NO] animated:YES completion:nil];
}

- (IBAction)bottomImageButtonPress:(id)sender
{
    [self setBottomViewVisible:NO];
}

- (void)showToolbar
{
    [self showToolbar:nil];
}

- (void)showToolbar:(OAPOIUIFilter *)filter
{
    [self showToolbar:filter clearsPoiFiltersOnClose:NO];
}

- (void)showToolbar:(OAPOIUIFilter *)filter clearsPoiFiltersOnClose:(BOOL)clearsPoiFiltersOnClose
{
    _clearsPoiFiltersOnToolbarClose = clearsPoiFiltersOnClose;
    if (!_searchToolbarViewController)
    {
        _searchToolbarViewController = [[OASearchToolbarViewController alloc] initWithNibName:@"OASearchToolbarViewController" bundle:nil];
        _searchToolbarViewController.searchDelegate = self;
    }
    [_searchToolbarViewController setFilter:filter];
    _searchToolbarViewController.toolbarTitle = (filter && ![filter.filterId isEqualToString:BY_NAME_FILTER_ID]) ? ([filter.filterId hasPrefix:topIndexBrandPrefix] ? filter.filterByName : filter.name) : [_textField.text trim];
    [[OARootViewController instance].mapPanel showToolbar:_searchToolbarViewController];
}

- (void) hideToolbar
{
    [[OARootViewController instance].mapPanel hideToolbar:_searchToolbarViewController];
}

- (void) resetSearch
{
    [self updateTextField:@""];
}

- (void) updateBarActionView
{
    if (!_historyEditing)
    {
        BOOL barActionButtonVisible = self.textField.text.length > 0;

        OASearchWord *word = [[self.searchUICore getPhrase] getLastSelectedWord];
        if (self.searchType == OAQuickSearchType::START_POINT || self.searchType == OAQuickSearchType::DESTINATION || self.searchType == OAQuickSearchType::INTERMEDIATE || self.searchType == OAQuickSearchType::HOME || self.searchType == OAQuickSearchType::WORK)
        {
            barActionButtonVisible = barActionButtonVisible && (word && word.result && word.getType != EOAObjectTypePoiType
                && word.getType != EOAObjectTypeFavoriteGroup);
        }
        if (barActionButtonVisible)
        {
            if (self.searchType == OAQuickSearchType::START_POINT || self.searchType == OAQuickSearchType::DESTINATION || self.searchType == OAQuickSearchType::INTERMEDIATE || self.searchType == OAQuickSearchType::HOME || self.searchType == OAQuickSearchType::WORK)
                [self setupBarActionView:BarActionSelectTarget title:nil];
            else
                [self setupBarActionView:BarActionShowOnMap title:nil];
        }
        else
        {
            [self setupBarActionView:BarActionNone title:nil];
        }
    }
}

- (void)setBottomViewVisible:(BOOL)visible
{
    if (visible)
    {
        if (!_bottomViewVisible)
        {
            _bottomView.hidden = NO;
            [UIView animateWithDuration:.25 animations:^{
                _bottomView.frame = CGRectMake(
                        0.,
                        self.view.frame.size.height - kBottomViewHeight - [OAUtilities getBottomMargin],
                        self.view.frame.size.width,
                        kBottomViewHeight + [OAUtilities getBottomMargin]
                );

                CGRect tableFrame = _tableView.frame;
                tableFrame.size.height -= _bottomView.frame.size.height;
                _tableView.frame = tableFrame;
            }];
        }
        _bottomViewVisible = YES;
    }
    else
    {
        if (_bottomViewVisible)
        {
            [UIView animateWithDuration:.25 animations:^{
                _bottomView.frame = CGRectMake(0., self.view.frame.size.height + 1, self.view.frame.size.width, kBottomViewHeight);

                CGRect tableFrame = _tableView.frame;
                tableFrame.size.height = self.view.frame.size.height - tableFrame.origin.y;
                _tableView.frame = tableFrame;
             } completion:^(BOOL finished) {
                _bottomView.hidden = YES;
            }];
        }
        _bottomViewVisible = NO;
    }
}

- (void)finishHistoryEditing
{
    _historyEditing = NO;
    [self setupBarActionView:BarActionNone title:nil];
}

-(void)setSearchNearMapCenter:(BOOL)searchNearMapCenter
{
    _searchNearMapCenter = searchNearMapCenter;

    if (self.isViewLoaded)
    {
        if (searchNearMapCenter)
        {
            _exploreViewController.searchLocation = _searchLocation;
            _exploreViewController.searchNearMapCenter = searchNearMapCenter;
            [_addressViewController setMapCenterCoordinate:_searchLocation];
            [_categoriesViewController setMapCenterCoordinate:_searchLocation];
            [_tableController setMapCenterCoordinate:_searchLocation];
        }
        else
        {
            _exploreViewController.searchNearMapCenter = searchNearMapCenter;
            [_addressViewController resetMapCenterSearch];
            [_categoriesViewController resetMapCenterSearch];
            [_tableController resetMapCenterSearch];
        }
        [self updateSearchNearMapCenterLabel];

        if (self.isViewLoaded)
	        [self.view setNeedsLayout];
    }
}

-(void)setSearchType:(OAQuickSearchType)searchType
{
    _searchType = searchType;

    _addressViewController.searchType = searchType;
    _categoriesViewController.searchType = searchType;
    _tableController.searchType = searchType;
    _exploreViewController.hidesTracksInHistory = searchType != OAQuickSearchType::REGULAR;

    [self updateBarActionView];
}

- (void)setTabIndex:(NSInteger)tabIndex
{
    _tabIndex = tabIndex;
    if (self.isViewLoaded) {
        [self.tabs setSelectedSegmentIndex:tabIndex];
        [self tabChanged:nil];
    }
}

-(void)setMyLocation:(OsmAnd::PointI)myLocation
{
    _myLocation = myLocation;
    OsmAnd::LatLon latLon = OsmAnd::Utilities::convert31ToLatLon(myLocation);
    _searchLocation = CLLocationCoordinate2DMake(latLon.latitude, latLon.longitude);
    _exploreViewController.searchLocation = _searchLocation;

    OASearchSettings *settings = [[self.searchUICore getSearchSettings] setOriginalLocation:[[CLLocation alloc] initWithLatitude:_searchLocation.latitude longitude:_searchLocation.longitude]];
    [self.searchUICore updateSettings:settings];

    if (self.isViewLoaded)
        [self.view setNeedsLayout];
}

-(void)updateNavbar
{
    OASearchWord *lastWord = [self.searchUICore getPhrase].getLastSelectedWord;
    BOOL hasLastWordWithLocation = lastWord && lastWord.getLocation;
    BOOL showBarActionView = _barActionType != BarActionNone && (!_modalInput || hasLastWordWithLocation);
    BOOL showInputView = _barActionType != BarActionEditHistory;
    BOOL showMapCenterSearch = !showBarActionView && _searchNearMapCenter && self.searchQuery.length == 0 && _distanceFromMyLocation > 0;
    BOOL showTabs = [self tabsVisible] && _barActionType != BarActionEditHistory;
    CGRect topViewFrame = _topView.frame;
    CGFloat statusBarHeight = MAX(10., self.view.safeAreaInsets.top);
    UIEdgeInsets margins = self.view.layoutMargins;
    CGFloat contentWidth = self.view.bounds.size.width - margins.left - margins.right;
    CGFloat cancelWidth = MAX(self.btnCancel.bounds.size.width,
            ceil([self.btnCancel sizeThatFits:CGSizeMake(CGFLOAT_MAX, self.btnCancel.bounds.size.height)].width) + 8.);
    topViewFrame.size.height = (showInputView ? kInitialSearchToolbarHeight + statusBarHeight : statusBarHeight) + (showMapCenterSearch || showBarActionView ? kBarActionViewHeight : 0.0)  + (showTabs ? kTabsHeight : 0.0);

    _textField.hidden = !showInputView;
    _btnCancel.hidden = !showInputView || _modalInput;
    _barActionView.hidden = !showBarActionView;
    _searchNearCenterView.hidden = !showMapCenterSearch;
    _tabs.hidden = !showTabs;

    _barActionView.frame = CGRectMake(0.0, showInputView ? 40.0 + statusBarHeight : statusBarHeight, topViewFrame.size.width, _barActionView.bounds.size.height);
    [self adjustViewPosition:_searchNearCenterView byHeight:showInputView ? 40.0 : 0.0];

    CGFloat actionLeft = MAX(margins.left, self.view.safeAreaInsets.left);
    CGFloat actionRight = self.view.bounds.size.width - MAX(margins.right, self.view.safeAreaInsets.right);
    CGRect actionImageFrame = _barActionImageView.frame;
    actionImageFrame.origin.x = actionLeft;
    _barActionImageView.frame = actionImageFrame;
    CGRect actionLeftButtonFrame = _barActionLeftImageButton.frame;
    actionLeftButtonFrame.origin.x = actionLeft;
    _barActionLeftImageButton.frame = actionLeftButtonFrame;
    CGRect actionRightButtonFrame = _barActionImageButton.frame;
    actionRightButtonFrame.origin.x = actionRight - actionRightButtonFrame.size.width;
    _barActionImageButton.frame = actionRightButtonFrame;
    CGRect actionTextFrame = _barActionTextButton.frame;
    actionTextFrame.origin.x = CGRectGetMaxX(actionImageFrame);
    actionTextFrame.size.width = MAX(0., CGRectGetMinX(actionRightButtonFrame) - actionTextFrame.origin.x);
    _barActionTextButton.frame = actionTextFrame;

    CGRect nearbyButtonFrame = _btnMyLocation.frame;
    nearbyButtonFrame.origin.x = actionRight - nearbyButtonFrame.size.width;
    _btnMyLocation.frame = nearbyButtonFrame;
    CGRect nearbyLabelFrame = _lbSearchNearCenter.frame;
    nearbyLabelFrame.origin.x = actionLeft + 10.;
    nearbyLabelFrame.size.width = MAX(0., nearbyButtonFrame.origin.x - nearbyLabelFrame.origin.x);
    _lbSearchNearCenter.frame = nearbyLabelFrame;

    [self adjustViewPosition:_btnCancel byHeight:kCancelButtonY];
    [self adjustViewPosition:_leftImageButton byHeight:kLeftImageButtonY];

    if (_modalInput)
    {
        self.leftImageButton.hidden = NO;
        CGRect buttonFrame = self.leftImageButton.frame;
        buttonFrame.origin.x = MAX(self.view.safeAreaInsets.left, margins.left - 8.);
        self.leftImageButton.frame = buttonFrame;
        CGFloat fieldX = CGRectGetMaxX(buttonFrame);
        self.textField.frame = CGRectMake(fieldX, 5 + statusBarHeight, MAX(0., self.view.bounds.size.width - margins.right - fieldX), self.textField.frame.size.height);
    }
    else
    {
        self.leftImageButton.hidden = YES;
        self.textField.frame = CGRectMake(margins.left, 5 + statusBarHeight, MAX(0., contentWidth - cancelWidth - 8), self.textField.frame.size.height);
        self.tabs.frame = CGRectMake(margins.left, self.tabs.frame.origin.y, contentWidth, self.tabs.frame.size.height);
        self.btnCancel.frame = CGRectMake(self.view.bounds.size.width - margins.right - cancelWidth, self.btnCancel.frame.origin.y, cancelWidth, self.btnCancel.frame.size.height);
    }

    _topView.frame = topViewFrame;
    _tableView.frame = CGRectMake(
            0.,
            topViewFrame.size.height,
            topViewFrame.size.width,
            self.view.frame.size.height - topViewFrame.size.height - (_bottomViewVisible ? self.view.frame.size.height - _bottomView.frame.origin.y : 0.)
    );
    _pageController.view.frame = _tableView.frame;
}

-(void)updateSearchNearMapCenterLabel
{
    _lbSearchNearCenter.text = [NSString stringWithFormat:@"%@ %@ %@", OALocalizedString(@"you_searching"), [OAOsmAndFormatter getFormattedDistance:self.distanceFromMyLocation], OALocalizedString(@"from_location")];
}

- (void) adjustViewPosition:(UIView *)view byHeight:(CGFloat)height
{
    CGRect frame = view.frame;
    CGFloat statusBarHeight = MAX(10., self.view.safeAreaInsets.top);
    frame.origin.y = statusBarHeight + height;
    view.frame = frame;
}

-(void)showWaitingIndicator
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [_leftImgView setHidden:YES];
        [_activityIndicatorView setHidden:NO];
        [_activityIndicatorView startAnimating];
    });
}

-(void)showSearchIcon
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [_activityIndicatorView setHidden:YES];
        [_leftImgView setHidden:NO];
    });
}

-(void)moveGestureDetected:(id)sender
{
    [self.textField resignFirstResponder];
}

- (void)dismissTextEditing:(UITapGestureRecognizer *)gestureRecognizer
{
    [self.textField resignFirstResponder];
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

#pragma mark - Keyboard Notifications

// Called when the UIKeyboardDidShowNotification is sent.
- (void)keyboardWillShow:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.view addGestureRecognizer:_tblMove];

        NSDictionary *userInfo = [notification userInfo];
        CGRect keyboardRect = [userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        keyboardRect = [self.view convertRect:keyboardRect fromView:nil];
        CGFloat keyboardHeight = keyboardRect.size.height;
        CGFloat duration = [userInfo[UIKeyboardAnimationDurationUserInfoKey] floatValue];
        NSInteger animationCurve = [userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];

        if (_bottomViewVisible)
        {
            [UIView animateWithDuration:duration delay:0. options:animationCurve animations:^{
                _bottomView.frame = CGRectMake(
                        0,
                        self.view.frame.size.height - keyboardHeight - kBottomViewHeight,
                        self.view.frame.size.width,
                        kBottomViewHeight
                );
            }                completion:nil];
        }
    });
}

// Called when the UIKeyboardWillHideNotification is sent
- (void)keyboardWillBeHidden:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.view removeGestureRecognizer:_tblMove];

        NSDictionary *userInfo = [notification userInfo];
        CGRect keyboardRect = [userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
        keyboardRect = [self.view convertRect:keyboardRect fromView:nil];
        CGFloat duration = [userInfo[UIKeyboardAnimationDurationUserInfoKey] floatValue];
        NSInteger animationCurve = [userInfo[UIKeyboardAnimationCurveUserInfoKey] integerValue];

        if (_bottomViewVisible)
        {
            [UIView animateWithDuration:duration delay:0. options:animationCurve animations:^{
                _bottomView.frame = CGRectMake(
                        0,
                        self.view.frame.size.height - kBottomViewHeight - [OAUtilities getBottomMargin],
                        self.view.frame.size.width,
                        kBottomViewHeight + [OAUtilities getBottomMargin]
                );
            }                completion:nil];
        }
    });
}


- (void)updateDistanceAndDirection
{
    @synchronized(self)
    {
        if (_paused || _cancelPrev || _searchNearMapCenter || [[NSDate date] timeIntervalSince1970] - self.lastUpdate < 0.3)
            return;
        
        dispatch_async(dispatch_get_main_queue(), ^{
            self.lastUpdate = [[NSDate date] timeIntervalSince1970];
            [_tableController updateDistanceAndDirection];
            [_exploreViewController updateDistanceAndDirection];
            [_addressViewController updateDistanceAndDirection];
        });
    }
}

- (void) updateHint
{
    if (self.addressSearch)
        self.textField.placeholder = OALocalizedString(@"type_address");
    else
        self.textField.placeholder = OALocalizedString(@"search_poi_category_hint");
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
    // Dispose of any resources that can be recreated.
}

- (void) enterModalInputLayout
{
    self.modalInput = YES;
    [self updateNavbar];
}

- (void) restoreInputLayout
{
    self.modalInput = NO;
    [self updateNavbar];
}

- (void) restoreSearch
{
    if (self.addressSearch)
        [self startAddressSearch];
    else
        [self stopAddressSearch];

    if (self.storedOriginalLocation)
    {
        // Restore previous search location
        [self.searchUICore updateSettings:[[self.searchUICore getSearchSettings] setOriginalLocation:self.storedOriginalLocation]];
        self.storedOriginalLocation = nil;
    }
    [self restoreInputLayout];
}

- (void) startAddressSearch
{
    OASearchSettings *settings = [[[[[[self.searchUICore getSearchSettings]
                                      setEmptyQueryAllowed:true]
                                     setAddressSearch:true]
                                    setSortByName:false]
                                   setSearchTypes:@[[OAObjectType withType:EOAObjectTypeCity], [OAObjectType withType:EOAObjectTypeVillage], [OAObjectType withType:EOAObjectTypePostcode], [OAObjectType withType:EOAObjectTypeHouse], [OAObjectType withType:EOAObjectTypeStreetIntersection], [OAObjectType withType:EOAObjectTypeStreet],[OAObjectType withType:EOAObjectTypeLocation], [OAObjectType withType:EOAObjectTypePartialLocation]]]
                                  setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
}

- (void) startCitySearch
{
    OASearchSettings *settings = [[[[[[self.searchUICore getSearchSettings]
                                      setEmptyQueryAllowed:true]
                                     setAddressSearch:true]
                                    setSortByName:true]
                                   setSearchTypes:@[[OAObjectType withType:EOAObjectTypeCity], [OAObjectType withType:EOAObjectTypeVillage]]]
                                  setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
    [self enterModalInputLayout];
}

- (void) startNearestCitySearch
{
    OASearchSettings *settings = [[[[[[self.searchUICore getSearchSettings]
                                      setEmptyQueryAllowed:true]
                                     setAddressSearch:true]
                                    setSortByName:false]
                                   setSearchTypes:@[[OAObjectType withType:EOAObjectTypeCity]]]
                                  setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
}

- (void) startLastCitySearch:(CLLocation *)latLon
{
    OASearchSettings *settings = [self.searchUICore getSearchSettings];
    self.storedOriginalLocation = [settings getOriginalLocation];
    settings = [[[[[[settings setEmptyQueryAllowed:true]
                    setAddressSearch:true]
                   setSortByName:false]
                  setSearchTypes:@[[OAObjectType withType:EOAObjectTypeCity]]]
                 setOriginalLocation:latLon]
                setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
}

- (void) startPostcodeSearch
{
    OASearchSettings *settings = [[[[[[self.searchUICore getSearchSettings]
                                      setSearchTypes:@[[OAObjectType withType:EOAObjectTypePostcode]]]
                                     setEmptyQueryAllowed:false]
                                    setAddressSearch:true]
                                   setSortByName:true]
                                  setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
    [self enterModalInputLayout];
}

- (void) stopAddressSearch
{
    OASearchSettings *settings = [[[[[[self.searchUICore getSearchSettings]
                                      resetSearchTypes]
                                     setEmptyQueryAllowed:false]
                                    setSortByName:false]
                                   setAddressSearch:false]
                                  setRadiusLevel:1];

    [self.searchUICore updateSettings:settings];
}

- (void) reloadCities
{
    if (self.citySearchedRect)
    {
        CLLocation *loc = [[self.searchUICore getSearchSettings] getOriginalLocation];
        if (loc)
        {
            OsmAnd::PointI loc31 = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(loc.coordinate.latitude, loc.coordinate.longitude));
            if ([self.citySearchedRect contains:loc31.x top:loc31.y right:loc31.x bottom:loc31.y])
                return;
        }
    }
    [self startNearestCitySearch];
    __weak OAQuickSearchViewController *selfWeak = self;
    [self runCoreSearch:@"" updateResult:NO searchMore:NO onSearchStarted:nil onPublish:nil onSearchFinished:^BOOL(OASearchPhrase *phrase) {

        OASearchResultCollection *res = [selfWeak getResultCollection];

        OAAppSettings *settings = [OAAppSettings sharedManager];
        NSMutableArray<NSMutableArray<OAQuickSearchListItem *> *> *data = [NSMutableArray array];

        selfWeak.citySearchedRect = [phrase getRadiusBBox31ToSearch:1000];
        OASearchResult *lastCity = nil;
        if (res)
        {
            selfWeak.citiesLoaded = [res getCurrentSearchResults].count > 0;
            unsigned long long lastCityId = settings.lastSearchedCity;
            for (OASearchResult *sr in [res getCurrentSearchResults])
            {
                if (sr.objectType == EOAObjectTypeCity && ((OACity *) sr.object).addrId == lastCityId) {
                    lastCity = sr;
                    break;
                }
            }
        }
        NSMutableArray<OAQuickSearchListItem *> *rows = [NSMutableArray array];

        NSString *lastCityName = (!lastCity ? settings.lastSearchedCityName : lastCity.localeName);
        if (lastCityName.length > 0)
        {
            NSString *selectStreets = OALocalizedString(@"select_street");
            NSString *inCityName = [NSString stringWithFormat:OALocalizedString(@"shared_string_in_name"), lastCityName];
            NSMutableAttributedString *selectStreetsInCityAttr = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@ %@", selectStreets, inCityName]];
            [selectStreetsInCityAttr addAttribute:NSForegroundColorAttributeName value:[UIColor colorNamed:ACColorNameTextColorActive] range:NSMakeRange(0, selectStreets.length)];
            [selectStreetsInCityAttr addAttribute:NSForegroundColorAttributeName value:[UIColor colorNamed:ACColorNameTextColorSecondary] range:NSMakeRange(selectStreets.length + 1, inCityName.length)];

            [rows addObject:[[OAQuickSearchButtonListItem alloc] initWithIcon:[UIImage imageNamed:ACImageNameIcActionStreetName] attributedText:selectStreetsInCityAttr onClickFunction:^(id sender) {
                if (!lastCity)
                {
                    unsigned long long lastCityId = settings.lastSearchedCity;
                    CLLocation *lastCityPoint = settings.lastSearchedPoint;
                    if (lastCityId != -1 && lastCityPoint)
                    {
                        [selfWeak startLastCitySearch:lastCityPoint];
                        BOOL __block cityFound = NO;
                        [selfWeak runCoreSearch:@"" updateResult:NO searchMore:NO onSearchStarted:^(OASearchPhrase *phrase) {
                            //
                        } onPublish:^(OASearchResultCollection *res, BOOL append) {
                            if (res) {
                                for (OASearchResult *sr in [res getCurrentSearchResults])
                                {
                                    if (sr.objectType == EOAObjectTypeCity && ((OACity *) sr.object).addrId == lastCityId)
                                    {
                                        cityFound = YES;
                                        [selfWeak completeQueryWithObject:sr];
                                        break;
                                    }
                                }
                            }
                        } onSearchFinished:^BOOL(OASearchPhrase *phrase) {
                            if (!cityFound)
                                [selfWeak replaceQueryWithText:[lastCityName stringByAppendingString:@" "]];

                            return NO;
                        }];
                        [selfWeak restoreSearch];
                    }
                    else
                    {
                        [selfWeak replaceQueryWithText:[lastCityName stringByAppendingString:@" "]];
                    }
                }
                else
                {
                    [selfWeak completeQueryWithObject:lastCity];
                }
                [selfWeak.textField becomeFirstResponder];
            }]];
        }

        [rows addObject:[[OAQuickSearchButtonListItem alloc] initWithIcon:[UIImage imageNamed:ACImageNameIcActionBuildingNumber] text:OALocalizedString(@"select_city") onClickFunction:^(id sender) {
            selfWeak.textField.placeholder = OALocalizedString(@"type_city_town");
            [selfWeak startCitySearch];
            [selfWeak updateTabsVisibility:NO];
            [selfWeak runCoreSearch:@"" updateResult:NO searchMore:NO];
            [selfWeak.textField becomeFirstResponder];
        }]];

        [rows addObject:[[OAQuickSearchButtonListItem alloc] initWithIcon:[UIImage imageNamed:ACImageNameIcActionPostcode] text:OALocalizedString(@"select_postcode") onClickFunction:^(id sender) {
            selfWeak.textField.placeholder = OALocalizedString(@"type_postcode");
            [selfWeak startPostcodeSearch];
            [selfWeak updateData:[NSMutableArray<OAQuickSearchListItem *> array] append:NO];
            [selfWeak updateTabsVisibility:NO];
            [selfWeak.textField becomeFirstResponder];
        }]];
        
        [rows addObject:[[OAQuickSearchButtonListItem alloc] initWithIcon:[UIImage imageNamed:ACImageNameIcCustomLocationMarker] text:OALocalizedString(@"coords_search") onClickFunction:^(id sender) {
            CLLocation *latLon = [[selfWeak.searchUICore getSearchSettings] getOriginalLocation];
            OAQuickSearchCoordinatesViewController *vc = [[OAQuickSearchCoordinatesViewController alloc] initWithLat:latLon.coordinate.latitude lon:latLon.coordinate.longitude];
            UINavigationController *navigationController = [[UINavigationController alloc] initWithRootViewController:vc];
            navigationController.modalPresentationStyle = UIModalPresentationFullScreen;
            [selfWeak presentViewController:navigationController animated:YES completion:nil];

        }]];

        [data addObject:rows];

        if (res)
        {
            NSArray<OASearchResult *> *currentSearchResults = [res getCurrentSearchResults];
            if (currentSearchResults.count > 0)
            {
                NSMutableArray<OAQuickSearchListItem *> *rows = [NSMutableArray array];
                [rows addObject:[[OAQuickSearchHeaderListItem alloc] initWithName:OALocalizedString(@"nearest_cities")]];
                int limit = 15;
                for (OASearchResult *sr in currentSearchResults)
                {
                    if (limit > 0)
                        [rows addObject:[[OAQuickSearchListItem alloc] initWithSearchResult:sr]];
                    else
                        break;

                    limit--;
                }
                [data addObject:rows];
            }
        }
        [_addressViewController setData:data];
        return YES;
    }];
    [self restoreSearch];
}

- (void) reloadCategories
{
    [_categoriesViewController reloadData];
}

- (void) reloadHistory
{
    [_exploreViewController reloadData];
}

- (void) hidePoi
{
    [OAPOIFiltersHelper.sharedInstance hidePoiFilters];
    OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
    [mapVC updatePoiLayer];
}

-(void) updateData:(NSMutableArray<OAQuickSearchListItem *> *)dataArray append:(BOOL)append
{
    [_tableController updateData:@[dataArray] append:append];
}

-(void) updateTextField:(NSString *)text
{
    NSString *t = (text ? text : @"");
    _textField.text = t;
    [self textFieldValueChanged:_textField];
}

-(void) setupView
{
    NSString *locale = [OAAppSettings sharedManager].settingPrefMapLanguage.get;
    BOOL transliterate = [OAAppSettings sharedManager].settingMapLanguageTranslit.get;
    OASearchSettings *settings = [[self.searchUICore getSearchSettings] setLang:locale ? locale : @"" transliterateIfMissing:transliterate];
    [self.searchUICore updateSettings:settings];
}

- (void) addHistoryItem:(OASearchResult *)searchResult
{
    if (![[OAAppSettings sharedManager].searchHistory get] || self.fromNavigation)
        return;

    OAHistoryItem *item;
    if (searchResult.objectType == EOAObjectTypeGpxTrack)
        item = [OAQuickSearchListItem trackHistoryItem:searchResult];
    else if (searchResult.location)
        item = [OAQuickSearchListItem historyItem:searchResult];
    if (item)
        [[OAHistoryHelper sharedInstance] addPoint:item];
}

- (void)addCategoryHistoryItem:(OASearchResult *)searchResult
{
    if (![[OAAppSettings sharedManager].searchHistory get])
        return;

    OAHistoryItem *item = [OAQuickSearchListItem categoryHistoryItem:searchResult];
    if (item)
        [[OAHistoryHelper sharedInstance] addPoint:item];
}

- (IBAction) btnCancelClicked:(id)sender
{
    [self dismissViewControllerAnimated:YES completion:self.onCloseCallback];
}

- (IBAction) btnMyLocationClicked:(id)sender
{
    if (!_searchNearMapCenter)
        return;

    CLLocation* newLocation = [OsmAndApp instance].locationServices.lastKnownLocation;
    if (newLocation)
    {
        self.myLocation = OsmAnd::Utilities::convertLatLonTo31(OsmAnd::LatLon(newLocation.coordinate.latitude, newLocation.coordinate.longitude));
        [self setSearchNearMapCenter:NO];

        [UIView animateWithDuration:.25 animations:^{
            [self.view layoutIfNeeded];
        } completion:^(BOOL finished) {
            if (self.addressSearch && [self tabsVisible])
                [self reloadCities];
        }];
    }
}

- (IBAction) textFieldValueChanged:(id)sender
{
    // hide poi
    [self hidePoi];
    [self hideToolbar];
    [self updateHint];

    NSString *newQueryText = _textField.text;
    BOOL textEmpty = newQueryText.length == 0;
    [self updateTabsVisibility:textEmpty];
    [self showSearchIcon];
    if (textEmpty && self.addressSearch) {
        [self startAddressSearch];
    }
    if (textEmpty && self.poiFilterApplied)
    {
        self.poiFilterApplied = NO;
        [self reloadCategories];
    }
    if ([self.searchQuery localizedCaseInsensitiveCompare:newQueryText] != NSOrderedSame)
    {
        [self cancelResultPreparation];
        self.searchQuery = newQueryText;
        if (self.searchQuery.length == 0)
        {
            [self restoreInputLayout];
            [self.searchUICore resetPhrase];
            [self.searchUICore cancelSearch:NO];
        }
        else
        {
            [self runSearch];
        }
    }
    else if (self.runSearchFirstTime)
    {
        self.runSearchFirstTime = NO;
        [self runSearch];
    }

    if (self.isViewLoaded)
	    [self.view setNeedsLayout];
}

- (OAPOIUIFilter *) createPOIUIFilterWithTopIndexFilter:(OATopIndexFilter *)topIndexFilter
{
    OAPOIUIFilter *filter = [[OAPOIFiltersHelper sharedInstance] getFilterById:[topIndexFilter getFilterId]];
    if (filter)
    {
        return filter;
    }
    else if ([self.searchHelper getResultCollection])
    {
        NSArray<OASearchResult *> *searchResults = [[self.searchHelper getResultCollection] getCurrentSearchResults];
        NSMapTable<OAPOICategory *, NSMutableSet<NSString *> *> *acceptedTypes = [NSMapTable strongToStrongObjectsMapTable];
        for (OASearchResult *res in searchResults)
        {
            if ([res.object isKindOfClass:[OAPOI class]])
            {
                OAPOI *poi = (OAPOI *) res.object;
                OAPOICategory *poiCategory = poi.type.category;
                NSMutableSet<NSString *> *subtypes = [acceptedTypes objectForKey:poiCategory];
                if (!subtypes)
                {
                    subtypes = [NSMutableSet set];
                    [acceptedTypes setObject:subtypes forKey:poiCategory];
                }
                [subtypes addObject:poi.subType];
            }
        }
        
        filter = [[OAPOIFiltersHelper sharedInstance] getFilter:topIndexFilter acceptedTypes:acceptedTypes];
        return filter;
    }

    return nil;
}

- (void) goToPoint:(double)latitude longitude:(double)longitude
{
    OAPOI *poi = [[OAPOI alloc] init];
    poi.latitude = latitude;
    poi.longitude = longitude;
    poi.nameLocalized = @"";

    [self goToPoint:poi];
}

- (void) goToPoint:(OAPOI *)poi
{
    OAMapViewController* mapVC = [OARootViewController instance].mapPanel.mapViewController;
    OATargetPoint *targetPoint = [mapVC.mapLayers.poiLayer getTargetPoint:poi touchLocation:nil];
    targetPoint.centerMap = YES;
    [[OARootViewController instance].mapPanel showContextMenu:targetPoint];

    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void) setResultCollection:(OASearchResultCollection *)resultCollection
{
    [self.searchHelper setResultCollection:resultCollection];
}

- (OASearchResultCollection *) getResultCollection
{
    return [self.searchHelper getResultCollection];
}

-(void) runSearch
{
    [self runSearch:self.searchQuery];
}

- (void) runSearch:(NSString *)text
{
    [self showWaitingIndicator];
    OASearchSettings *settings = [self.searchUICore getSearchSettings];
    if ([settings getRadiusLevel] != 1)
        [self.searchUICore updateSettings:[settings setRadiusLevel:1]];

    [self runCoreSearch: text updateResult:YES searchMore:NO];
}

- (void) runCoreSearch:(NSString *)text updateResult:(BOOL)updateResult searchMore:(BOOL)searchMore
{
    [self showWaitingIndicator];
    [self runCoreSearch:text updateResult:updateResult searchMore:searchMore onSearchStarted:nil onPublish:^(OASearchResultCollection *res, BOOL append) {
        [self updateSearchResult:res append:append];
    } onSearchFinished:^BOOL(OASearchPhrase *phrase) {
        OASearchWord * lastSelectedWord = [[self.searchUICore getPhrase] getLastSelectedWord];
        if (_tableController != nil && [_tableController isShowResult] && [self isResultEmpty] && lastSelectedWord != nil)
        {
            [_tableController showOnMap:lastSelectedWord.result searchType:_tableController.searchType delegate:_tableController.delegate];
        }
        return YES;
    }];
}

- (void) runCoreSearch:(NSString *)text updateResult:(BOOL)updateResult searchMore:(BOOL)searchMore onSearchStarted:(OASearchStartedCallback)onSearchStarted onPublish:(OAPublishCallback)onPublish onSearchFinished:(OASearchFinishedCallback)onSearchFinished
{
    [self cancelResultPreparation];
    self.foundPartialLocation = false;
    [self updateBarActionView];
    self.interruptedSearch = false;
    self.searching = true;
    self.cancelPrev = true;

    OASearchResultCollection __block *regionResultCollection;
    OASearchCoreAPI __block *regionResultApi;
    NSMutableArray<OASearchResult *> __block *results = [NSMutableArray array];

    [self.searchUICore search:text delayedExecution:updateResult matcher:[[OAResultMatcher<OASearchResult *> alloc] initWithPublishFunc:^BOOL(OASearchResult *__autoreleasing *object) {

        OASearchResult *obj = *object;
        if (obj.objectType == EOAObjectTypeSearchStarted)
            self.cancelPrev = false;

        if (self.paused || self.cancelPrev)
            return NO;

        switch (obj.objectType)
        {
            case EOAObjectTypeSearchStarted:
            {
                if (onSearchStarted)
                {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        onSearchStarted(obj.requiredSearchPhrase);
                    });
                }
                break;
            }
            case EOAObjectTypeFilterFinished:
            {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self updateSearchResult:[self.searchUICore getCurrentSearchResult] append:NO];
                });
                break;
            }
            case EOAObjectTypeSearchFinished:
            {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (self.paused)
                        return;

                    self.searching = false;
                    if (!onSearchFinished || onSearchFinished(obj.requiredSearchPhrase))
                    {
                        [self showSearchIcon];
                        if ([self isResultEmpty])
                        {
                            [self addEmptyResult];
                        }
                        if ([self isSearchMoreAvailable:obj.requiredSearchPhrase])
                        {
                            [self addMoreButton];
                        }
                        else if (onPublish && [self isResultEmpty])
                        {
                            onPublish([self getResultCollection], false);
                            [self addEmptyResult];
                        }
                    }
                });
                break;
            }
            case EOAObjectTypeSearchApiFinished:
            {
                OASearchCoreAPI *searchApi = (OASearchCoreAPI *) obj.object;
                NSMutableArray<OASearchResult *> *apiResults;
                OASearchPhrase *phrase = obj.requiredSearchPhrase;
                OASearchCoreAPI *regionApi = regionResultApi;
                OASearchResultCollection *regionCollection = regionResultCollection;
                BOOL hasRegionCollection = (searchApi == regionApi && regionCollection);
                if (hasRegionCollection)
                    apiResults = [NSMutableArray arrayWithArray:[regionCollection getCurrentSearchResults]];
                else
                    apiResults = results;

                regionResultApi = nil;
                regionResultCollection = nil;
                results = [NSMutableArray array];
                [self showApiResults:apiResults phrase:phrase api:searchApi hasRegionCollection:hasRegionCollection onPublish:onPublish];
                break;
            }
            case EOAObjectTypeSearchApiRegionFinished:
            {
                regionResultApi = (OASearchCoreAPI *) obj.object;
                OASearchPhrase *regionPhrase = obj.requiredSearchPhrase;
                regionResultCollection = [[self.searchUICore createResultCollectionForPhrase:regionPhrase api:regionResultApi]
                    addSearchResults:results resortAll:YES removeDuplicates:YES];
                [self showRegionResults:regionResultCollection onPublish:onPublish];
                break;
            }
            case EOAObjectTypePartialLocation:
            {
                // do not show
                break;
            }
            default:
            {
                [results addObject:obj];
            }
        }

        return YES;

    } cancelledFunc:^BOOL {

        return self.paused || self.cancelPrev;
    }]];

    if (!searchMore)
    {
        [self setResultCollection:nil];
        if (!updateResult)
            [self updateSearchResult:nil append:NO];
    }
}

- (void) showApiResults:(NSArray<OASearchResult *> *)apiResults phrase:(OASearchPhrase *)phrase api:(id)api hasRegionCollection:(BOOL)hasRegionCollection onPublish:(OAPublishCallback)onPublish
{
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!_paused && !_cancelPrev)
        {
            BOOL append = [self getResultCollection] != nil;
            OASearchResultCollection *apiCollection = [self.searchUICore createResultCollectionForPhrase:phrase api:api];
            [apiCollection addSearchResults:apiResults resortAll:YES removeDuplicates:YES];
            if (append)
            {
                [self setResultCollection:[[self getResultCollection] combineWithCollection:apiCollection resort:YES removeDuplicates:YES]];
            }
            else
            {
                [self setResultCollection:apiCollection];
            }
            if (!hasRegionCollection && onPublish)
            {
                    onPublish([self getResultCollection], append);
            }
        }
    });
}

- (void) showRegionResults:(OASearchResultCollection *)regionResultCollection onPublish:(OAPublishCallback)onPublish
{
    dispatch_async(dispatch_get_main_queue(), ^{

        if (!_paused && !_cancelPrev)
        {
            if ([self getResultCollection])
            {
                OASearchResultCollection *resCollection = [[self getResultCollection] combineWithCollection:regionResultCollection resort:YES removeDuplicates:YES];
                if (onPublish)
                    onPublish(resCollection, YES);
            }
            else if (onPublish)
            {
                onPublish(regionResultCollection, NO);
            }
        }
    });
}

- (void) completeQueryWithObject:(OASearchResult *)sr
{
    [self addCategoryHistoryItem:sr];
    if ([sr.object isKindOfClass:[OAPOIType class]] && [((OAPOIType *) sr.object) isAdditional])
    {
        OAPOIType *additional = (OAPOIType *) sr.object;
        OAPOIBaseType *parent = additional.parentType;
        if (parent)
        {
            OAPOIUIFilter *custom = [[OAPOIFiltersHelper sharedInstance] getFilterById:[NSString stringWithFormat:@"%@%@", STD_PREFIX, parent.name]];
            if (custom)
            {
                [custom clearFilter];
                [custom updateTypesToAccept:parent];
                [custom setFilterByName:[[additional.name stringByReplacingOccurrencesOfString:@"_" withString:@":"] lowerCase]];

                OASearchPhrase *phrase = [self.searchUICore getPhrase];
                sr = [[OASearchResult alloc] initWithPhrase:phrase];
                sr.localeName = custom.name;
                sr.object = custom;
                sr.priority = SEARCH_AMENITY_TYPE_PRIORITY;
                sr.priorityDistance = 0;
                sr.objectType = EOAObjectTypePoiType;
            }
        }
    }
    [self.searchUICore selectSearchResult:sr];
    if (self.addressSearch)
    {
        [self startAddressSearch];
        if (sr.objectType == EOAObjectTypeCity)
        {
            OAAppSettings *settings = [OAAppSettings sharedManager];
            OACity *city = (OACity *) sr.object;
            settings.lastSearchedCity = city.addrId;
            settings.lastSearchedCityName = sr.localeName;
            settings.lastSearchedPoint = [[CLLocation alloc] initWithLatitude:city.latitude longitude:city.longitude];
        }
    }
    NSString *txt = [[self.searchUICore getPhrase] getText:YES];
    self.searchQuery = txt;
    [self updateTextField:txt];
    OASearchSettings *settings = [self.searchUICore getSearchSettings];
    if ([settings getRadiusLevel] != 1)
        [self.searchUICore updateSettings:[settings setRadiusLevel:1]];

    [self runCoreSearch:txt updateResult:NO searchMore:NO];
}

- (void) replaceQueryWithText:(NSString *)txt
{
    self.searchQuery = txt;
    [self updateTextField:txt];
    OASearchSettings *settings = [self.searchUICore getSearchSettings];
    if ([settings getRadiusLevel] != 1)
        [self.searchUICore updateSettings:[settings setRadiusLevel:1]];

    [self runCoreSearch:txt updateResult:NO searchMore:NO];
}

- (void) replaceQueryWithUiFilter:(OAPOIUIFilter *)filter nameFilter:(NSString *)nameFilter
{
    OASearchPhrase *searchPhrase = [self.searchUICore getPhrase];
    if ([searchPhrase isLastWord:EOAObjectTypePoiType])
    {
        self.poiFilterApplied = YES;
        OASearchResult *sr = [searchPhrase getLastSelectedWord].result;
        sr.object = filter;
        sr.localeName = [filter getName];
        [[self.searchUICore getPhrase] syncWordsWithResults];
        NSString *txt = [[filter getName] stringByAppendingString:(nameFilter.length > 0 && [filter isStandardFilter] ? [@" " stringByAppendingString:nameFilter] : @" ")];
        self.searchQuery = txt;
        [self updateTextField:txt];
        [self runCoreSearch:txt updateResult:NO searchMore:NO];
    }
}

- (void) clearLastWord
{
    if (self.textField.text.length > 0)
    {
        NSString *newText = [[self.searchUICore getPhrase] getTextWithoutLastWord];
        [self updateTextField:newText];
    }
}

- (BOOL)isSearchMoreAvailable:(OASearchPhrase *)phrase
{
    return [[self getResultCollection] hasMoreSpatialSearchResults] || [self.searchUICore isSearchMoreAvailable:phrase];
}

- (BOOL)showMoreSpatialSearchResults
{
    OASearchResultCollection *collection = [self getResultCollection];
    if (![collection showMoreSpatialSearchResults])
        return NO;

    [self updateSearchResult:collection append:NO];
    if ([self isSearchMoreAvailable:collection.phrase])
        [self addMoreButton];
    return YES;
}

- (void)increaseSearchRadius
{
    if ([self showMoreSpatialSearchResults])
        return;

    if (!self.interruptedSearch)
    {
        OASearchSettings *settings = [self.searchUICore getSearchSettings];
        [self.searchUICore updateSettings:[settings setRadiusLevel:[settings getRadiusLevel] + 1]];
    }
    // A wider spatial search returns the previous rows again; replace that collection.
    BOOL spatialResults = [[self getResultCollection] isSkipSorting];
    [self runCoreSearch:self.searchQuery updateResult:NO searchMore:!spatialResults];
}

- (void) addMoreButton
{
    if (_preparingResults)
    {
        _pendingMoreButton = YES;
        return;
    }
    __weak OAQuickSearchViewController *weakSelf = self;
    NSString *name = OALocalizedString([[self getResultCollection] hasMoreSpatialSearchResults] ? @"show_more" : @"search_POI_level_btn");
    OAQuickSearchMoreListItem *moreListItem = [[OAQuickSearchMoreListItem alloc] initWithName:name onClickFunction:^(id sender) {
        [weakSelf increaseSearchRadius];
    }];

    if (!_paused && !_cancelPrev)
    {
        [_tableController addItem:moreListItem groupIndex:0];
        [_tableController reloadData];
    }
}

- (void) addEmptyResult
{
    if (_preparingResults)
    {
        _pendingEmptyResult = YES;
        return;
    }
    OAQuickSearchEmptyResultListItem *item = [[OAQuickSearchEmptyResultListItem alloc] init];
    int minimalSearchRadius = [self.searchUICore getMinimalSearchRadius:self.searchUICore.getPhrase];
    if ([self.searchUICore isSearchMoreAvailable:self.searchUICore.getPhrase] && minimalSearchRadius != INT_MAX)
    {
        double rd = [OAOsmAndFormatter calculateRoundedDist:minimalSearchRadius];
        item.title = [NSString stringWithFormat:@"%@: %@", OALocalizedString(@"nothing_found"),
                      [OAOsmAndFormatter getFormattedDistance:rd withParams:[OsmAndFormatterParams noTrailingZeros]]];
    }

    if (!_paused && !_cancelPrev)
    {
        [_tableController addItem:item groupIndex:0];
        [_tableController reloadData];
    }
}

- (void)cancelResultPreparation
{
    _resultPresentationGeneration++;
    [_resultPreparationQueue cancelAllOperations];
    _preparingResults = NO;
    _pendingMoreButton = NO;
    _pendingEmptyResult = NO;
}

- (void)displayPreparedResults:(NSArray<OASearchResult *> *)results append:(BOOL)append
{
    NSMutableArray<OAQuickSearchListItem *> *rows = [NSMutableArray arrayWithCapacity:results.count];
    for (OASearchResult *result in results)
        [rows addObject:[[OAQuickSearchListItem alloc] initWithSearchResult:result]];
    [self updateData:rows append:append];
}

- (void)updateSearchResult:(OASearchResultCollection *)res append:(BOOL)append
{
    [self cancelResultPreparation];
    if (_paused)
        return;
    if (![res isKindOfClass:OASharedSearchResultCollection.class])
    {
        [self displayPreparedResults:[res getVisibleSpatialSearchResults] append:append];
        return;
    }

    _preparingResults = YES;
    NSUInteger generation = _resultPresentationGeneration;
    __weak OAQuickSearchViewController *weakSelf = self;
    NSBlockOperation *operation = [[NSBlockOperation alloc] init];
    __weak NSBlockOperation *weakOperation = operation;
    [operation addExecutionBlock:^{
        NSBlockOperation *currentOperation = weakOperation;
        NSArray<OASearchResult *> *results = [(OASharedSearchResultCollection *)res prepareVisibleResultsWithCancellation:^BOOL {
            return currentOperation.isCancelled;
        }];
        if (!results || currentOperation.isCancelled)
            return;
        dispatch_async(dispatch_get_main_queue(), ^{
            OAQuickSearchViewController *controller = weakSelf;
            if (!controller || currentOperation.isCancelled || controller->_resultPresentationGeneration != generation
                || controller.paused || controller.cancelPrev)
                return;
            controller->_preparingResults = NO;
            [controller displayPreparedResults:results append:append];
            if (controller->_pendingEmptyResult)
                [controller addEmptyResult];
            if (controller->_pendingMoreButton)
                [controller addMoreButton];
            controller->_pendingEmptyResult = NO;
            controller->_pendingMoreButton = NO;
        });
    }];
    [_resultPreparationQueue addOperation:operation];
}

- (void)createAndRefreshCustomFilter:(OAPOIUIFilter *)newFilter newName:(NSString *)newName
{
    if (newName.length > 0)
    {
        OAPOIUIFilter *filterToSave = [[OAPOIUIFilter alloc] initWithName:newName filterId:nil acceptedTypes:[newFilter getAcceptedTypes]];
        if (newFilter.filterByName.length > 0)
            [filterToSave setSavedFilterByName:newFilter.filterByName];

        if ([[OAPOIFiltersHelper sharedInstance] createPoiFilter:filterToSave])
        {
            [self.searchHelper refreshCustomPoiFilters];
            [self replaceQueryWithUiFilter:filterToSave nameFilter:@""];
            [self reloadCategories];
            [self.navigationController popToRootViewControllerAnimated:YES];
        }
    }
}

#pragma mark - UITextFieldDelegate

- (BOOL)textFieldShouldClear:(UITextField *)textField
{
    if (textField.text.length > 0)
    {
        NSString *newText = [[self.searchUICore getPhrase] getTextWithoutLastWord];
        [self updateTextField:newText];
        return NO;
    }
    return YES;
}

- (BOOL)textFieldShouldReturn:(UITextField *)sender
{
    return YES;
}

#pragma mark - UIPageViewControllerDataSource

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerBeforeViewController:(UIViewController *)viewController
{
    if (viewController == _exploreViewController)
        return nil;
    else if (viewController == _addressViewController)
        return _categoriesViewController;
    else
        return _exploreViewController;
}

- (UIViewController *)pageViewController:(UIPageViewController *)pageViewController viewControllerAfterViewController:(UIViewController *)viewController
{
    if (viewController == _addressViewController)
        return nil;
    else if (viewController == _categoriesViewController)
        return _addressViewController;
    else
        return _categoriesViewController;
}

#pragma mark - UIPageViewControllerDelegate

-(void)pageViewController:(UIPageViewController *)pageViewController didFinishAnimating:(BOOL)finished previousViewControllers:(NSArray<UIViewController *> *)previousViewControllers transitionCompleted:(BOOL)completed
{
    NSInteger prevTabIndex = _tabs.selectedSegmentIndex;
    if (pageViewController.viewControllers[0] == _exploreViewController)
        _tabs.selectedSegmentIndex = 0;
    else if (pageViewController.viewControllers[0] == _categoriesViewController)
        _tabs.selectedSegmentIndex = 1;
    else
        _tabs.selectedSegmentIndex = 2;

    if (prevTabIndex != _tabs.selectedSegmentIndex)
        [self processTabChange];
}

#pragma mark - OAQuickSearchTableController

- (void) didSelectResult:(OASearchResult *)result
{
    if (result.objectType == EOAObjectTypeSuggestion)
    {
        NSString *query = [result.localeName stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [self replaceQueryWithText:[query stringByAppendingString:@" "]];
    }
    else
    {
        [self completeQueryWithObject:result];
    }
}

- (void) didShowOnMap:(OASearchResult *)searchResult
{
    [self hideToolbar];
    [self addHistoryItem:searchResult];

    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)closeSearch
{
    [self hideToolbar];
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - OAAddressTableDelegate

- (void) reloadAddressData
{
    [self reloadCities];
}

#pragma mark - OACategoryTableDelegate

- (void)showCreateFilterScreen
{
    OAPOIUIFilter *filter = [[OAPOIFiltersHelper sharedInstance] getCustomPOIFilter];
    [filter clearFilter];
    OACustomPOIViewController *customPOIScreen = [[OACustomPOIViewController alloc] initWithFilter:filter];
    customPOIScreen.delegate = self;
    [self.navigationController pushViewController:customPOIScreen animated:YES];
}

- (void)showDeleteFiltersScreen:(NSArray<OAPOIUIFilter *> *)filters
{
    OADeleteCustomFiltersViewController *removeFiltersScreen = [[OADeleteCustomFiltersViewController alloc] initWithFilters:filters];
    removeFiltersScreen.delegate = self;
    [self.navigationController pushViewController:removeFiltersScreen animated:YES];
}

- (void)showRearrangeFiltersScreen:(NSArray<OAPOIUIFilter *> *)filters
{
    OARearrangeCustomFiltersViewController *rearrangeCategoriesScreen = [[OARearrangeCustomFiltersViewController alloc] initWithFilters:filters];
    [self.navigationController pushViewController:rearrangeCategoriesScreen animated:YES];
}

- (NSArray<OAPOIUIFilter *> *)getCustomFilters
{
    return [[OAPOIFiltersHelper sharedInstance] getUserDefinedPoiFilters:NO];
}

- (NSArray<OAPOIUIFilter *> *)getSortedFiltersIncludeInactive
{
    return [[OAPOIFiltersHelper sharedInstance] getSortedPoiFilters:NO];
}

#pragma mark - ExploreViewControllerDelegate

- (void)exploreDidSelectHistoryItem:(OAHistoryItem *)item
{
    if (item.hType == OAHistoryTypePoiType || item.hType == OAHistoryTypePoiFilter)
    {
        OASearchResult *searchResult = [OASearchHistoryAPI searchResultForHistoryItem:item];
        if (searchResult)
        {
            [self.navigationController popToViewController:self animated:YES];
            [self completeQueryWithObject:searchResult];
        }
        return;
    }
    if (item.hType == OAHistoryTypeGpxFile)
    {
        OASearchResult *searchResult = [OASearchHistoryAPI searchResultForHistoryItem:item];
        if (searchResult)
            [_tableController showOnMap:searchResult searchType:self.searchType delegate:self];
        return;
    }
    if (self.searchType == OAQuickSearchType::REGULAR)
    {
        NSString *lang = [OAAppSettings sharedManager].settingPrefMapLanguage.get;
        BOOL transliterate = [OAAppSettings sharedManager].settingMapLanguageTranslit.get;
        [OAQuickSearchTableController showHistoryItemOnMap:item lang:lang ?: @"" transliterate:transliterate preferredZoom:item.preferredZoom];
    }
    else if (self.searchType == OAQuickSearchType::START_POINT || self.searchType == OAQuickSearchType::DESTINATION || self.searchType == OAQuickSearchType::INTERMEDIATE || self.searchType == OAQuickSearchType::HOME || self.searchType == OAQuickSearchType::WORK)
    {
        double latitude = item.latitude;
        double longitude = item.longitude;
        OAPointDescription *pointDescription = [[OAPointDescription alloc] initWithType:POINT_TYPE_LOCATION typeName:item.typeName name:item.name];

        if (self.searchType == OAQuickSearchType::START_POINT || self.searchType == OAQuickSearchType::DESTINATION || self.searchType == OAQuickSearchType::INTERMEDIATE)
        {
            [[OARootViewController instance].mapPanel setRouteTargetPoint:self.searchType == OAQuickSearchType::DESTINATION intermediate:self.searchType == OAQuickSearchType::INTERMEDIATE latitude:latitude longitude:longitude pointDescription:pointDescription];
        }
        else if (self.searchType == OAQuickSearchType::HOME)
        {
            [[OATargetPointsHelper sharedInstance] setHomePoint:[[CLLocation alloc] initWithLatitude:latitude longitude:longitude] description:pointDescription];
        }
        else if(self.searchType == OAQuickSearchType::WORK)
        {
            [[OATargetPointsHelper sharedInstance] setWorkPoint:[[CLLocation alloc] initWithLatitude:latitude longitude:longitude] description:pointDescription];
        }
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)exploreDidSelectPopularPlace:(OAPOI *)poi
{
    OASearchResult *searchResult = [[OASearchResult alloc] initWithPhrase:[self.searchUICore getPhrase]];
    searchResult.object = poi;
    searchResult.objectType = EOAObjectTypePoi;
    searchResult.localeName = poi.nameLocalized.length > 0 ? poi.nameLocalized : poi.name;
    searchResult.location = [poi getLocation];
    searchResult.preferredZoom = PREFERRED_POI_ZOOM;
    searchResult.cityName = poi.cityName;
    [_tableController showOnMap:searchResult searchType:self.searchType delegate:self];
}

- (void)exploreDidRequestShowPopularPlacesOnMap
{
    OAPOIUIFilter *filter = [[OAPOIFiltersHelper sharedInstance] getTopWikiPoiFilter];
    if (!filter)
        return;

    [[OAPOIFiltersHelper sharedInstance] replaceSelectedPoiFilters:filter];
    [[OARootViewController instance].mapPanel.mapViewController updatePoiLayer];
    [self showToolbar:filter];
    _searchToolbarViewController.toolbarTitle = OALocalizedString(@"popular_places");
    [self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - UIGestureRecognizerDelegate

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch
{
    return gestureRecognizer != _dismissEditingTap || ![touch.view isDescendantOfView:self.textField];
}

- (BOOL) gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
    return YES;
}

#pragma mark - OAPOIFilterViewDelegate

- (BOOL)updateFilter:(OAPOIUIFilter *)filter nameFilter:(NSString *)nameFilter
{
    [self.searchHelper refreshCustomPoiFilters];
    [self replaceQueryWithUiFilter:filter nameFilter:nameFilter];
    return YES;
}

- (BOOL)removeFilter:(OAPOIUIFilter *)filter
{
    if ([[OAPOIFiltersHelper sharedInstance] removePoiFilter:filter])
    {
        [self.searchHelper refreshCustomPoiFilters];
        [self reloadCategories];
        [self clearLastWord];
        return YES;
    }
    else
    {
        return NO;
    }
}

- (UIAlertController *)createSaveFilterDialog:(OAPOIUIFilter *)filter customSaveAction:(BOOL)customSaveAction
{
    UIAlertController *saveDialog = [UIAlertController alertControllerWithTitle:OALocalizedString(@"access_hint_enter_name") message:OALocalizedString(@"new_filter_desc") preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction* actionCancel = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_cancel") style:UIAlertActionStyleCancel handler:nil];
    [saveDialog addAction:actionCancel];

    if (!customSaveAction) {
        UIAlertAction *actionSave = [UIAlertAction actionWithTitle:OALocalizedString(@"shared_string_save") style:UIAlertActionStyleDefault handler:^(UIAlertAction *_Nonnull action) {
            [self searchByUIFilter:filter newName:saveDialog.textFields[0].text willSaved:YES];
        }];
        [saveDialog addAction:actionSave];
    }

    [saveDialog addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull textField) {
        textField.text = filter.name;
    }];

    return saveDialog;
}

- (void)searchByUIFilter:(OAPOIUIFilter *)filter newName:(nullable NSString *)newName willSaved:(BOOL)willSaved
{
    OASearchResult *sr = [[OASearchResult alloc] initWithPhrase:[_searchUICore getPhrase]];
    sr.localeName = [filter getName];
    sr.object = filter;
    sr.priority = 0;
    sr.objectType = EOAObjectTypePoiType;
    [_searchUICore selectSearchResult:sr];
    [self setBottomViewVisible:!willSaved];

    NSString *txt = [[filter getName] stringByAppendingString:@" "];
    self.searchQuery = txt;
    [self updateTextField:txt];
    OASearchSettings *settings = [[_searchUICore getPhrase] getSettings];
    if ([settings getRadiusLevel] != 1)
        [_searchUICore updateSettings:[settings setRadiusLevel:1]];

    [self runCoreSearch:txt updateResult:NO searchMore:NO];

    if (willSaved)
        [self createAndRefreshCustomFilter:filter newName:newName];
}

#pragma mark - OASearchToolbarViewControllerProtocol

- (void)searchToolbarOpenSearch:(OAPOIUIFilter *)filter
{
    if ([filter.filterId isEqualToString:BY_NAME_FILTER_ID])
        [[OAPOIFiltersHelper sharedInstance] removeSelectedPoiFilter:filter];

    if (filter)
    {
        [[OARootViewController instance].mapPanel hideToolbar:_searchToolbarViewController];
        [[OARootViewController instance].mapPanel openSearch:filter location:[[CLLocation alloc] initWithLatitude:_searchLocation.latitude longitude:_searchLocation.longitude] searchQuery:_searchQuery ?: @""];
    }
    else
    {
        [[OARootViewController instance].mapPanel openSearch];
    }
}

- (void)searchToolbarClose
{
    [self resetSearch];
    OAPOIFiltersHelper *filtersHelper = [OAPOIFiltersHelper sharedInstance];
    if (_clearsPoiFiltersOnToolbarClose)
        [filtersHelper clearGeneralSelectedPoiFilters];
    else
        [filtersHelper hidePoiFilters];
    [[OARootViewController instance].mapPanel.mapViewController updatePoiLayer];
    [[OARootViewController instance].mapPanel hideToolbar:_searchToolbarViewController];
}

#pragma mark - OAPOIFiltersRemoveDelegate

- (BOOL)removeFilters:(NSArray<OAPOIUIFilter *> *)filters
{
    OAPOIFiltersHelper *filtersHelper = [OAPOIFiltersHelper sharedInstance];
    BOOL removed = YES;
    for (OAPOIUIFilter *filter in filters)
        if (![filtersHelper removePoiFilter:filter])
            removed = NO;
    [self.searchHelper refreshCustomPoiFilters];
    [self reloadCategories];
    return removed;
}

- (BOOL) isResultEmpty
{
    return [[self getResultCollection] getVisibleSpatialSearchResults].count == 0;
}

@end
