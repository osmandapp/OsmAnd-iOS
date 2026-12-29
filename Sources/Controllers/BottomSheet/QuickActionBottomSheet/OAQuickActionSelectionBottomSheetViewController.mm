//
//  OAQuickActionSelectionBottomSheetViewController.m
//  OsmAnd
//
//  Created by Paul on 4/18/19.
//  Copyright © 2019 OsmAnd. All rights reserved.
//

#import "OAQuickActionSelectionBottomSheetViewController.h"
#import "OAActionConfigurationViewController.h"
#import "Localization.h"
#import "OABottomSheetHeaderCell.h"
#import "OAColors.h"
#import "OAAppData.h"
#import "OARootViewController.h"
#import "OASwitchableAction.h"
#import "OASimpleTableViewCell.h"
#import "OAMapStyleAction.h"
#import "OANavRouteLineColorAction.h"
#import "OAIndexConstants.h"
#import "OAMapSource.h"
#import "OAAutoObserverProxy.h"
#import "OAObservable.h"
#import "OsmAnd_Maps-Swift.h"
#import "GeneratedAssetSymbols.h"

#define kButtonsDividerTag 150
#define kMessageFieldIndex 1

@interface OAQuickActionSelectionBottomSheetScreen ()

@end

@implementation OAQuickActionSelectionBottomSheetScreen
{
    OsmAndAppInstance _app;
    OAQuickActionSelectionBottomSheetViewController *vwController;
    NSArray* _data;
    
    OASwitchableAction *_action;
    EOAQASelectionType _type;
    OAAutoObserverProxy *_appModeObserver;
}

@synthesize tableData, tblView;

- (id) initWithTable:(UITableView *)tableView viewController:(OAQuickActionSelectionBottomSheetViewController *)viewController param:(id)param
{
    self = [super init];
    if (self)
    {
        _action = param;
        [self initOnConstruct:tableView viewController:viewController];
    }
    return self;
}

- (void) initOnConstruct:(UITableView *)tableView viewController:(OAQuickActionSelectionBottomSheetViewController *)viewController
{
    _app = [OsmAndApp instance];
    
    vwController = viewController;
    tblView = tableView;
    tblView.separatorStyle = UITableViewCellSeparatorStyleNone;
    
    [self initData];
}

- (void)dealloc
{
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)deinitView
{
    [self removeOrientationObservers];
}

- (void)removeOrientationObservers
{
    [[NSNotificationCenter defaultCenter] removeObserver:self name:kNotificationSetProfileSetting object:nil];
    [_appModeObserver detach];
    _appModeObserver = nil;
}

- (void)updateOrientationObserver
{
    [self removeOrientationObservers];
    if (vwController.type == EOAQASelectionTypeOrientation)
    {
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onProfileSettingSet:) name:kNotificationSetProfileSetting object:nil];
        _appModeObserver = [[OAAutoObserverProxy alloc] initWith:self
                                                     withHandler:@selector(onApplicationModeChanged)
                                                      andObserve:_app.applicationModeChangedObservable];
    }
}

- (void)onApplicationModeChanged
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [tblView reloadData];
    });
}

- (void)onProfileSettingSet:(NSNotification *)notification
{
    NSSet<NSString *> *preferenceKeys = notification.userInfo[kPreferenceKeysUserInfoKey];
    if ([preferenceKeys containsObject:[OAAppSettings sharedManager].rotateMap.key])
        [tblView reloadData];
}

- (void) setupView
{
    [self updateOrientationObserver];
    [[self.vwController.buttonsView viewWithTag:kButtonsDividerTag] removeFromSuperview];
    NSMutableArray *arr = [NSMutableArray array];
    NSArray *params = _action.loadListFromParams;
    [arr addObject:@{
                     @"type" : [OABottomSheetHeaderCell reuseIdentifier],
                     @"title" : _action.getDescrTitle,
                     @"description" : @""
                     }];
    if (vwController.type == EOAQASelectionTypeStyle)
    {
        if ([_action isKindOfClass:OAMapStyleAction.class])
        {
            OAMapStyleAction *mapStyleAction = (OAMapStyleAction *) _action;
            for (NSString *param in params)
            {
                OAMapSource *source = mapStyleAction.offlineMapSources[param];
                if (!source)
                    continue;
                [arr addObject:@{
                    @"type" : [OASimpleTableViewCell reuseIdentifier],
                    @"title" : param,
                    @"source" : source,
                    @"img" : [NSString stringWithFormat:@"img_mapstyle_%@", [source.resourceId stringByReplacingOccurrencesOfString:RENDERER_INDEX_EXT withString:@""]]
                }];
            }
        }
    }
    else if (vwController.type == EOAQASelectionTypeTerrainScheme)
    {
        for (NSString *palette in params)
        {
            TerrainMode *mode = [TerrainMode byKey:palette];
            if (mode)
            {
                OASPaletteItemGradient *paletteItem = [[GradientPaletteHelper shared] paletteItemWithFileName:[mode mainFile]];
                if (paletteItem)
                {
                    [arr addObject:@{
                        @"type": [OASimpleTableViewCell reuseIdentifier],
                        @"title": [mode getDefaultDescription],
                        @"value": [paletteItem getColorPalette],
                        @"desc": [PaletteCollectionHandler createDescriptionForPalette:paletteItem],
                        @"param": @[palette]
                    }];
                }
            }
        }
    }
    else if (vwController.type == EOAQASelectionTypeOrientation)
    {
        for (NSString *key in params)
        {
            [arr addObject:@{
                @"type" : [OASimpleTableViewCell reuseIdentifier],
                @"title" : [CompassModeWrapper titleForKey:key],
                @"value" : @([CompassModeWrapper valueFor:key]),
                @"param" : @[key],
                @"img" : [CompassModeWrapper iconNameWithAppThemeForKey:key]
            }];
        }
    }
    else if (vwController.type == EOAQASelectionTypeRouteLineColor)
    {
        for (NSString *key in params)
        {
            NSDictionary *item = [(OANavRouteLineColorAction *) _action getColoringItem:key];
            [arr addObject:@{
                @"type" : [OASimpleTableViewCell reuseIdentifier],
                @"title" : item[@"title"],
                @"param" : @[key],
                @"img" : item[@"icon"]
            }];
        }
    }
    else
    {
        for (NSArray *pair in params)
        {
            [arr addObject:@{
                             @"type" : [OASimpleTableViewCell reuseIdentifier],
                             @"title" : pair.lastObject,
                             @"value" : pair.firstObject,
                             @"param" : pair,
                             @"img" : ACImageNameIcCustomMapStyle
                             }];
        }
    }
    _data = [NSArray arrayWithArray:arr];
}

- (void) initData
{
}

#pragma mark - UITableViewDataSource

- (NSInteger) numberOfSectionsInTableView:(UITableView *)tableView
{
    return 1;
}

- (NSInteger) tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return _data.count;
}

- (UITableViewCell*) tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary *item = _data[indexPath.row];
    
    if ([item[@"type"] isEqualToString:[OABottomSheetHeaderCell reuseIdentifier]])
    {
        OABottomSheetHeaderCell* cell = [tableView dequeueReusableCellWithIdentifier:[OABottomSheetHeaderCell reuseIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OABottomSheetHeaderCell reuseIdentifier] owner:self options:nil];
            cell = (OABottomSheetHeaderCell *)[nib objectAtIndex:0];
            cell.backgroundColor = UIColor.clearColor;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.separatorInset = UIEdgeInsetsMake(0., DBL_MAX, 0., 0.);
        }
        if (cell)
        {
            cell.titleView.text = item[@"title"];
            cell.sliderView.layer.cornerRadius = 3.0;
        }
        return cell;
    }
    else if ([item[@"type"] isEqualToString:[OASimpleTableViewCell reuseIdentifier]])
    {
        OASimpleTableViewCell* cell = nil;
        cell = [tableView dequeueReusableCellWithIdentifier:[OASimpleTableViewCell reuseIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASimpleTableViewCell reuseIdentifier] owner:self options:nil];
            cell = (OASimpleTableViewCell *)[nib objectAtIndex:0];
        }
        
        if (cell)
        {
            if (vwController.type == EOAQASelectionTypeTerrainScheme)
            {
                cell.leftIconView.layer.cornerRadius = 3;
                OASColorPalette *colorPalette = item[@"value"];
                [PaletteCollectionHandler applyGradientTo:cell.leftIconView
                                                     with:colorPalette];
                [cell descriptionVisibility:YES];
                cell.descriptionLabel.text = item[@"desc"];
                cell.descriptionLabel.numberOfLines = 1;
            }
            else
            {
                NSString *imgName = item[@"img"];
                cell.leftIconView.image = imgName ? [UIImage imageNamed:imgName] : nil;

                NSString *desc = item[@"descr"];
                cell.descriptionLabel.text = desc;
                [cell descriptionVisibility:desc.length != 0];
            }

            cell.titleLabel.text = item[@"title"];
            BOOL isActive;
            switch (vwController.type)
            {
                case EOAQASelectionTypeSource:
                case EOAQASelectionTypeStyle:
                {
                    isActive = [_app.data.lastMapSource.name isEqualToString:item[@"title"]];
                    break;
                }
                case EOAQASelectionTypeOverlay:
                {
                    isActive = [_app.data.overlayMapSource.name isEqualToString:item[@"title"]]
                    || (_app.data.overlayMapSource == nil && [item[@"value"] isEqualToString:@"no_overlay"]);
                    break;
                }
                case EOAQASelectionTypeUnderlay:
                {
                    isActive = [_app.data.underlayMapSource.name isEqualToString:item[@"title"]]
                    || (_app.data.underlayMapSource == nil && [item[@"value"] isEqualToString:@"no_underlay"]);
                    break;
                }
                case EOAQASelectionTypeOrientation:
                {
                    isActive = [[OAAppSettings sharedManager].rotateMap get] == [item[@"value"] integerValue];
                    break;
                }
                case EOAQASelectionTypeTerrainScheme:
                {
                    OASRTMPlugin *plugin = (OASRTMPlugin *) [OAPluginsHelper getPlugin:OASRTMPlugin.class];
                    NSArray<NSString *> *param = item[@"param"];
                    isActive = plugin && param.firstObject && [[plugin getTerrainMode] isIdentifiedBy:param.firstObject];
                    break;
                }
                case EOAQASelectionTypeRouteLineColor:
                {
                    isActive = [[_action selectedItem] isEqualToString:[item[@"param"] firstObject]];
                    break;
                }
                default:
                {
                    isActive = NO;
                    break;
                }
            }
            cell.accessoryType = isActive ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            cell.accessibilityLabel = cell.titleLabel.text;
            cell.accessibilityValue = OALocalizedString(isActive ? @"shared_string_selected" : @"shared_string_not_selected");
        }
        return cell;
    }
    else
    {
        return nil;
    }
}

- (NSDictionary *) getItem:(NSIndexPath *)indexPath
{
    return _data[indexPath.row];
}

#pragma mark - UITableViewDelegate

- (CGFloat) tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
    return 0.001;
}

- (CGFloat) tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
    return 10.0;
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section
{
    view.hidden = YES;
}

- (NSIndexPath *) tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary *item = _data[indexPath.row];
    if (![item[@"type"] isEqualToString:[OABottomSheetHeaderCell reuseIdentifier]])
        return indexPath;
    else
        return nil;
}

- (void) tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary *item = _data[indexPath.row];
    if (vwController.type == EOAQASelectionTypeStyle)
    {
        OAMapSource *newMapSource = item[@"source"];
        _app.data.lastMapSource = newMapSource;
    }
    else
    {
        [_action executeWithParams:item[@"param"]];
    }
    [tableView deselectRowAtIndexPath:indexPath animated:true];
    [self.vwController dismiss];
}

- (void)doneButtonPressed
{
    OAActionConfigurationViewController *actionScreen = [[OAActionConfigurationViewController alloc] initWithAction:_action isNew:NO];
    [[OARootViewController instance].navigationController pushViewController:actionScreen animated:YES];
    [self.vwController dismiss];
}

@synthesize vwController;

@end

@interface OAQuickActionSelectionBottomSheetViewController ()

@end

@implementation OAQuickActionSelectionBottomSheetViewController

- (instancetype) initWithAction:(OASwitchableAction *)action type:(EOAQASelectionType)type
{
    _type = type;
    return [super initWithParam:action];
}

- (void) setupView
{
    if (!self.screenObj)
        self.screenObj = [[OAQuickActionSelectionBottomSheetScreen alloc] initWithTable:self.tableView viewController:self param:self.customParam];
    
    [super setupView];
}

- (void)additionalSetup
{
    [super additionalSetup];
    self.doneButton.layer.borderWidth = 2.0;
    self.doneButton.layer.borderColor = UIColorFromRGB(color_primary_purple).CGColor;
    [self.doneButton setBackgroundColor:[UIColorFromRGB(color_coordinates_background) colorWithAlphaComponent:.1]];
    [self.doneButton setTitleColor:UIColorFromRGB(color_primary_purple) forState:UIControlStateNormal];
}

- (void)applyLocalization
{
    [self.cancelButton setTitle:OALocalizedString(@"shared_string_cancel") forState:UIControlStateNormal];
    [self.doneButton setTitle:OALocalizedString(@"quick_action_edit_action") forState:UIControlStateNormal];
}

@end
