//
//  OAOsmandDevelopmentViewController.m
//  OsmAnd Maps
//
//  Created by nnngrach on 01.06.2022.
//  Copyright © 2022 OsmAnd. All rights reserved.
//

#import "OAOsmandDevelopmentViewController.h"
#import "OsmAndApp.h"
#import "OALocationServices.h"
#import "OAAppSettings.h"
#import "Localization.h"
#import "OALocationSimulation.h"
#import "OAValueTableViewCell.h"
#import "OATableRowData.h"
#import "OATableDataModel.h"
#import "OATableSectionData.h"
#import "OAOsmandDevelopmentSimulateLocationViewController.h"
#import "OAOsmandDevelopmentPlugin.h"
#import "OAPlugin.h"
#import "OAChoosePlanHelper.h"
#import "OAIAPHelper.h"
#import "OAProducts.h"
#import "OARootViewController.h"
#import "OAMapPanelViewController.h"
#import "OAMapViewController.h"
#import "OAMapRendererView.h"
#import "OAUtilities.h"
#import "OAIndexConstants.h"
#import "OAPluginsHelper.h"
#import "OASwitchTableViewCell.h"
#import "OAObservable.h"
#import "OsmAnd_Maps-Swift.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface OAOsmandDevelopmentViewController () <OAOsmandDevelopmentSimulateLocationDelegate, UIDocumentPickerDelegate>

@end

@implementation OAOsmandDevelopmentViewController
{
    OsmAndAppInstance _app;
    OATableDataModel *_data;
    OAOsmandDevelopmentPlugin *_plugin;
}

NSString *const kCellSwitchIsOnKey = @"kCellSwitchIsOnKey";
NSString *const kUse3dIconsKey = @"kUse3dIconsKey";
NSString *const kBatterySavingModeKey = @"kBatterySavingModeKey";
NSString *const kEnableMsaaKey = @"kEnableMsaaKey";
NSString *const kShowTouchesKey = @"kShowTouchesKey";
NSString *const kVisualizingButtonGridKey = @"kVisualizingButtonGridKey";
NSString *const kSimulateLocationKey = @"kSimulateLocationKey";
NSString *const kAisTrackerSimulationKey = @"kAisTrackerSimulationKey";
NSString *const kAisTrackerDebugLoggingKey = @"kAisTrackerDebugLoggingKey";
NSString *const kTraceRenderingKey = @"kTraceRenderingKey";
NSString *const kSimulateOBDDataKey = @"kSimulateOBDDataKey";
NSString *const kShowFreeVersionBannerKey = @"kShowFreeVersionBannerKey";
NSString *const kShowDiscountBottomSheetKey = @"kShowDiscountBottomSheetKey";
NSString *const kImageCacheKey = @"kImageCacheKey";
NSString *const kBLEScanerKey = @"kBLEScanerKey";
NSString *const kShowPrimitivesDebugInfoKey = @"kShowPrimitivesDebugInfoKey";
NSString *const kSpatialTextSearchKey = @"kSpatialTextSearchKey";


#pragma mark - Initialization

- (void)commonInit
{
    _app = [OsmAndApp instance];
    _plugin = (OAOsmandDevelopmentPlugin *) [OAPluginsHelper getPlugin:OAOsmandDevelopmentPlugin.class];
}

- (void)registerNotifications
{
    [self addNotification:OAIAPProductPurchasedNotification selector:@selector(productPurchased:)];
}

#pragma mark - Base UI

- (NSString *)getTitle
{
    return OALocalizedString(@"debugging_and_development");
}

- (NSString *)getTableHeaderDescription
{
    return OALocalizedString(@"osm_editing_settings_descr");
}

- (EOABaseNavbarColorScheme)getNavbarColorScheme
{
    return EOABaseNavbarColorSchemeOrange;
}

#pragma mark - Table data

- (void)generateData
{
    BOOL isRouteAnimating = [[OsmAndApp instance].locationServices.locationSimulation isRouteAnimating];
    _data = [OATableDataModel model];
    __weak __typeof(self) weakSelf = self;
    OATableSectionData *simulationSection = [OATableSectionData sectionData];
    simulationSection.headerText = OALocalizedString(@"osmand_depelopment_simulate_location_section");
    [simulationSection addRowFromDictionary:@{
        kCellTypeKey : [OAValueTableViewCell getCellIdentifier],
        kCellKeyKey : kSimulateLocationKey,
        kCellTitleKey : OALocalizedString(@"simulate_your_location"),
        kCellDescrKey : isRouteAnimating ? OALocalizedString(@"simulate_in_progress") : @"",
        @"actionBlock" : (^void(){ [weakSelf openSimulateLocationSettings]; })
    }];
    
    [simulationSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kSimulateOBDDataKey,
        kCellTitleKey : OALocalizedString(@"simulate_obd"),
        @"isOn" : @([[OAAppSettings sharedManager].simulateOBDData get])
    }];

    [simulationSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kShowFreeVersionBannerKey,
        kCellTitleKey : OALocalizedString(@"show_free_version_banner"),
        @"isOn" : @([[OAAppSettings sharedManager].shouldShowFreeVersionBanner get])
    }];

    [simulationSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kShowDiscountBottomSheetKey,
        kCellTitleKey : OALocalizedString(@"show_discount_bottom_sheet"),
        @"isOn" : @([[OAAppSettings sharedManager].shouldShowDiscountBottomSheet get])
    }];
    if (OAAppSettings.sharedManager.shouldShowDiscountBottomSheet.get)
        [simulationSection addRowFromDictionary:@{kCellTypeKey : SegmentTextTableViewCell.reuseIdentifier}];

    AisTrackerPlugin *aisPlugin = (AisTrackerPlugin *)[OAPluginsHelper getPlugin:AisTrackerPlugin.class];
    
    [_data addSection:simulationSection];

    if (aisPlugin)
    {
        OATableSectionData *aisSection = [OATableSectionData sectionData];
        aisSection.headerText = OALocalizedString(@"plugin_ais_tracker_name");
        
        [aisSection addRowFromDictionary:@{
            kCellTypeKey : [OAValueTableViewCell getCellIdentifier],
            kCellKeyKey : kAisTrackerSimulationKey,
            kCellTitleKey : OALocalizedString(@"ais_load_data"),
            kCellDescrKey : aisPlugin.simulationFileName ?: @"",
            @"actionBlock" : (^void(){ [weakSelf openAisSimulationFilePicker]; })
        }];
        
        [aisSection addRowFromDictionary:@{
            kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
            kCellKeyKey : kAisTrackerDebugLoggingKey,
            kCellTitleKey : @"AIS logging",
            @"isOn" : @([AisLogger shared].isEnabled)
        }];
        [_data addSection:aisSection];
    }
    
    OATableSectionData *renderingSection = [OATableSectionData sectionData];
    renderingSection.headerText = OALocalizedString(@"shared_string_appearance");
    [renderingSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kUse3dIconsKey,
        kCellTitleKey : OALocalizedString(@"osmand_depelopment_use_3d_icons"),
        @"isOn" : @([[OAAppSettings sharedManager].use3dIconsByDefault get])
    }];
    [renderingSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kBatterySavingModeKey,
        kCellTitleKey : OALocalizedString(@"battery_saving_mode"),
        @"isOn" : @([[OAAppSettings sharedManager].batterySavingMode get])
    }];
    [renderingSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kEnableMsaaKey,
        kCellTitleKey : OALocalizedString(@"enable_msaa_carplay"),
        @"isOn" : @([[OAAppSettings sharedManager].enableMsaaForСarPlay get])
    }];
    [renderingSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kShowTouchesKey,
        kCellTitleKey : OALocalizedString(@"show_touches"),
        @"isOn" : @([[OAAppSettings sharedManager].showTouches get])
    }];
    [renderingSection addRowFromDictionary:@{
        kCellTypeKey : [OAValueTableViewCell getCellIdentifier],
        kCellKeyKey : kVisualizingButtonGridKey,
        kCellTitleKey : OALocalizedString(@"visualizing_button_grid"),
        @"actionBlock" : (^void(){ [weakSelf openVisualizingButtonGridSettings]; })
    }];
    [_data addSection:renderingSection];
    
    OATableSectionData *renderingDebugSection = [OATableSectionData sectionData];
    renderingDebugSection.headerText = OALocalizedString(@"map_text");
    [renderingDebugSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kTraceRenderingKey,
        kCellTitleKey : OALocalizedString(@"trace_rendering"),
        @"isOn" : @([[OAAppSettings sharedManager].debugRenderingInfo get])
    }];
    
    [renderingDebugSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kShowPrimitivesDebugInfoKey,
        kCellTitleKey : OALocalizedString(@"show_debug_tile"),
        @"isOn" : @([[OAAppSettings sharedManager].showPrimitivesDebugInfo get])
    }];
    
    [_data addSection:renderingDebugSection];

    OATableSectionData *searchSection = [OATableSectionData sectionData];
    searchSection.headerText = OALocalizedString(@"shared_string_search");
    [searchSection addRowFromDictionary:@{
        kCellTypeKey : [OASwitchTableViewCell getCellIdentifier],
        kCellKeyKey : kSpatialTextSearchKey,
        kCellTitleKey : OALocalizedString(@"use_spatial_search"),
        @"isOn" : @([[OAAppSettings sharedManager].useSharedSearch get])
    }];
    [_data addSection:searchSection];
    
    OATableSectionData *imageСacheSection = [OATableSectionData sectionData];
    imageСacheSection.headerText = OALocalizedString(@"image_cache");
    [imageСacheSection addRowFromDictionary:@{
        kCellTypeKey : [OAValueTableViewCell getCellIdentifier],
        kCellKeyKey : kImageCacheKey,
        kCellTitleKey : OALocalizedString(@"image_cache"),
        @"actionBlock" : (^void(){
        [weakSelf showModalViewController:[ImageCacheInfoViewController new]];
    })
    }];
    [_data addSection:imageСacheSection];
    
    OATableSectionData *BLEScannerSection = [OATableSectionData sectionData];
    BLEScannerSection.headerText = OALocalizedString(@"ble_scanner");
    [BLEScannerSection addRowFromDictionary:@{
        kCellTypeKey : [OAValueTableViewCell getCellIdentifier],
        kCellKeyKey : kBLEScanerKey,
        kCellTitleKey : OALocalizedString(@"ble_scanner"),
        @"actionBlock" : (^void(){
        [weakSelf showModalViewController:[BLEScannerViewController new]];
    })
    }];
    [_data addSection:BLEScannerSection];
}

- (NSInteger)sectionsCount
{
    return _data.sectionCount;
}

- (NSString *)getTitleForHeader:(NSInteger)section
{
    return [_data sectionDataForIndex:section].headerText;
}

- (NSInteger)rowsCount:(NSInteger)section
{
    return [_data rowCount:section];
}

- (UITableViewCell *)getRow:(NSIndexPath *)indexPath
{
    OATableRowData *item = [_data itemForIndexPath:indexPath];
    NSString *type = item.cellType;
    
    if ([type isEqualToString:SegmentTextTableViewCell.reuseIdentifier])
    {
        SegmentTextTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:type];
        if (!cell)
            cell = [NSBundle.mainBundle loadNibNamed:type owner:self options:nil].firstObject;
        OAAppSettings *settings = OAAppSettings.sharedManager;
        [cell configureSegmentedControlWithTitles:@[OALocalizedString(@"product_title_pro"), OALocalizedString(@"product_title_plus")]
                             selectedSegmentIndex:settings.simulateMapsPlusDiscount.get ? 1 : 0 selectedTitles:nil];
        cell.didSelectSegmentIndex = ^(NSInteger index) {
            [settings.simulateMapsPlusDiscount set:index == 1];
        };
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if ([type isEqualToString:[OAValueTableViewCell getCellIdentifier]])
    {
        OAValueTableViewCell* cell = [self.tableView dequeueReusableCellWithIdentifier:[OAValueTableViewCell getCellIdentifier]];
        if (cell == nil)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OAValueTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OAValueTableViewCell *)[nib objectAtIndex:0];
            [cell descriptionVisibility:NO];
            [cell leftIconVisibility:NO];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        if (cell)
        {
            cell.titleLabel.text = item.title;
            cell.valueLabel.text = item.descr;
        }
        return cell;
    }
    else if ([type isEqualToString:[OASwitchTableViewCell getCellIdentifier]])
    {
        OASwitchTableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:[OASwitchTableViewCell getCellIdentifier]];
        if (!cell)
        {
            NSArray *nib = [[NSBundle mainBundle] loadNibNamed:[OASwitchTableViewCell getCellIdentifier] owner:self options:nil];
            cell = (OASwitchTableViewCell *) nib[0];
            [cell leftIconVisibility:NO];
            [cell descriptionVisibility:NO];
        }
        if (cell)
        {
            cell.titleLabel.text = item.title;
            [cell descriptionVisibility:item.descr.length > 0];
            cell.descriptionLabel.text = item.descr;
            cell.switchView.on = [item boolForKey:@"isOn"];
            cell.switchView.tag = indexPath.section << 10 | indexPath.row;
            [cell.switchView removeTarget:self action:NULL forControlEvents:UIControlEventValueChanged];
            [cell.switchView addTarget:self action:@selector(onSwitchPressed:) forControlEvents:UIControlEventValueChanged];
        }
        return cell;
    }
    return nil;
}

- (void)onSwitchPressed:(UISwitch *)sender
{
    UISwitch *switchView = (UISwitch *) sender;
    NSIndexPath *indexPath = [NSIndexPath indexPathForRow:switchView.tag & 0x3FF inSection:switchView.tag >> 10];
    OATableRowData *item = [_data itemForIndexPath:indexPath];
    
    if ([item.key isEqualToString:kUse3dIconsKey])
    {
        [[OAAppSettings sharedManager].use3dIconsByDefault set:sender.isOn];
        [[[OsmAndApp instance] mapSettingsChangeObservable] notifyEvent];
    }
    else if ([item.key isEqualToString:kBatterySavingModeKey])
    {
        [[OAAppSettings sharedManager].batterySavingMode set:sender.isOn];
        [OARootViewController.instance.mapPanel.mapViewController applyFrameRefreshRateLimit];
    }
    else if ([item.key isEqualToString:kEnableMsaaKey])
    {
        [[OAAppSettings sharedManager].enableMsaaForСarPlay set:sender.isOn];
        if (UIApplication.sharedApplication.isCarPlayConnected)
            [OARootViewController.instance.mapPanel.mapViewController.mapView setMSAAEnabled:sender.isOn];
    }
    else if ([item.key isEqualToString:kShowTouchesKey])
    {
        [[OAAppSettings sharedManager].showTouches set:sender.isOn];
        [[TouchIndicatorController shared] apply];
    }
    else if ([item.key isEqualToString:kSimulateOBDDataKey]) {
        [[OAAppSettings sharedManager].simulateOBDData set:sender.isOn];
        if (!sender.isOn)
            [[DeviceHelper shared] disconnectOBDSimulator];
    }
    else if ([item.key isEqualToString:kShowFreeVersionBannerKey])
    {
        [[OAAppSettings sharedManager].shouldShowFreeVersionBanner set:sender.isOn];
    }
    else if ([item.key isEqualToString:kShowDiscountBottomSheetKey])
    {
        [[OAAppSettings sharedManager].shouldShowDiscountBottomSheet set:sender.isOn];
        [self generateData];
        [self.tableView reloadData];
    }
    else if ([item.key isEqualToString:kAisTrackerDebugLoggingKey])
    {
        [AisLogger shared].isEnabled = sender.isOn;
    }
    else if ([item.key isEqualToString:kTraceRenderingKey])
    {
        [[OAAppSettings sharedManager].debugRenderingInfo set:sender.isOn];
        _app.performanceMetricsEnabled = sender.isOn;
    } else if ([item.key isEqualToString:kShowPrimitivesDebugInfoKey]) {
        [[OAAppSettings sharedManager].showPrimitivesDebugInfo set:sender.isOn];
        [[_app mapSettingsChangeObservable] notifyEvent];
    }
    else if ([item.key isEqualToString:kSpatialTextSearchKey])
    {
        [[OAAppSettings sharedManager].useSharedSearch set:sender.isOn];
    }
}

- (void)onRowSelected:(NSIndexPath *)indexPath
{
    OATableRowData *item = [_data itemForIndexPath:indexPath];
    void (^actionBlock)() = [item objForKey:@"actionBlock"];
    if (actionBlock)
        actionBlock();
}

#pragma mark - Additions

- (void)openSimulateLocationSettings
{
    OAOsmandDevelopmentSimulateLocationViewController *vc = [[OAOsmandDevelopmentSimulateLocationViewController alloc] init];
    vc.simulateLocationDelegate = self;
    [self showViewController:vc];
}

- (void)openVisualizingButtonGridSettings
{
    ButtonGridVisualizationSettingsViewController *vc = [[ButtonGridVisualizationSettingsViewController alloc] initWithHudLayout:[[OARootViewController instance] mapPanel].hudViewController.mapHudLayout];
    [self showViewController:vc];
}

- (void)openAisSimulationFilePicker
{
    NSArray<UTType *> *contentTypes = @[
        UTTypePlainText,
        UTTypeText
    ];
    UIDocumentPickerViewController *documentPickerVC = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:contentTypes asCopy:YES];
    documentPickerVC.allowsMultipleSelection = NO;
    documentPickerVC.delegate = self;
    [self presentViewController:documentPickerVC animated:YES completion:nil];
}

- (void)openProPlanScreen
{
    if (![OAIAPHelper isOsmAndProAvailable])
        [OAChoosePlanHelper showChoosePlanScreenWithProduct:[OAIAPHelper sharedInstance].proMonthly navController:self.navigationController];
}

- (void)productPurchased:(NSNotification *)notification
{
    dispatch_async(dispatch_get_main_queue(), ^{
        [self generateData];
        [self.tableView reloadData];
    });
}

#pragma mark - OAOsmandDevelopmentSimulateLocationDelegate

- (void)onSimulateLocationInformationUpdated
{
    [self generateData];
    [self.tableView reloadData];
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls
{
    if (urls.count == 0)
        return;

    AisTrackerPlugin *aisPlugin = (AisTrackerPlugin *)[OAPluginsHelper getPlugin:AisTrackerPlugin.class];
    if (!aisPlugin)
        return;

    NSURL *url = urls.firstObject;
    if (![aisPlugin isEnabled])
        [OAPluginsHelper enablePlugin:aisPlugin enable:YES recreateControls:NO];
    [aisPlugin startAisSimulation:url];
    [OsmAndApp.instance.data.mapLayersConfiguration setLayer:@"ais_tracker_layer" Visibility:YES];
    [OARootViewController.instance.mapPanel.mapViewController updateLayer:@"ais_tracker_layer"];
    [self generateData];
    [self.tableView reloadData];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *toastView = self.view.window ?: OARootViewController.instance.view;
        [OAUtilities showToast:@"AIS simulation" details:url.lastPathComponent duration:5 inView:toastView];
    });
}

@end
