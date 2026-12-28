//
//  OASearchToolbarViewController.m
//  OsmAnd
//
//  Created by Alexey Kulish on 06/02/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OASearchToolbarViewController.h"
#import "OAPOIUIFilter.h"
#import "GeneratedAssetSymbols.h"
#import "Localization.h"

@interface OASearchToolbarViewController ()

@end

@implementation OASearchToolbarViewController
{
    OAPOIUIFilter *_filter;
    UIButton *_listButton;
    UIButton *_keepButton;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    
    [self.titleButton setTitle:self.toolbarTitle forState:UIControlStateNormal];
    [self setupTrailingButtons];
}

- (void)setupTrailingButtons
{
    UIImageSymbolConfiguration *closeConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:19. weight:UIImageSymbolWeightMedium];
    [self.closeButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:closeConfiguration] forState:UIControlStateNormal];
    self.closeButton.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    self.closeButton.accessibilityLabel = OALocalizedString(@"shared_string_close");
    _listButton = [self createTrailingButton:ACImageNameIcCustomList label:OALocalizedString(@"shared_string_list") action:@selector(listPress:)];
    _keepButton = [self createTrailingButton:ACImageNameIcCustomOverlayMap label:OALocalizedString(@"poi_filter_keep_on_map") action:@selector(keepPress:)];
    [self updateTrailingButtons];
}

- (UIButton *)createTrailingButton:(NSString *)imageName label:(NSString *)label action:(SEL)action
{
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.frame = self.closeButton.frame;
    button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    button.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    [button setImage:[UIImage templateImageNamed:imageName] forState:UIControlStateNormal];
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self.navBarView addSubview:button];
    return button;
}

- (void)setListButtonVisible:(BOOL)listButtonVisible
{
    _listButtonVisible = listButtonVisible;
    [self updateTrailingButtons];
}

- (void)setKeepButtonVisible:(BOOL)keepButtonVisible
{
    _keepButtonVisible = keepButtonVisible;
    [self updateTrailingButtons];
}

- (void)updateTrailingButtons
{
    if (!_listButton)
        return;

    _listButton.hidden = !_listButtonVisible;
    _keepButton.hidden = !_keepButtonVisible;
    UIView *trailingButton = self.closeButton;
    for (UIButton *button in @[_listButton, _keepButton])
    {
        if (button.hidden)
            continue;
        button.frame = CGRectOffset(trailingButton.frame, -CGRectGetWidth(trailingButton.frame), 0.);
        trailingButton = button;
    }
    CGRect titleFrame = self.titleButton.frame;
    titleFrame.size.width = CGRectGetMinX(trailingButton.frame) - CGRectGetMinX(titleFrame) - 1.;
    self.titleButton.frame = titleFrame;
}

- (void)didReceiveMemoryWarning
{
    [super didReceiveMemoryWarning];
}

-(void)setToolbarTitle:(NSString *)toolbarTitle
{
    _toolbarTitle = toolbarTitle;
    if (self.titleButton)
        [self.titleButton setTitle:toolbarTitle forState:UIControlStateNormal];
}

-(int)getPriority
{
    return SEARCH_TOOLBAR_PRIORITY;
}

- (void)updateFrame:(BOOL)animated
{
    CGFloat leftMargin = OAUtilities.getLeftMargin;
    UIEdgeInsets insets = self.view.window ? self.view.window.safeAreaInsets : UIEdgeInsetsMake(0., leftMargin, 0., leftMargin);
    CGFloat width = DeviceScreenWidth;
    CGFloat height = self.navBarView.bounds.size.height;
    self.view.frame = CGRectMake(
                                 0.0,
                                 self.delegate ? [self.delegate toolbarTopPosition] : [OAUtilities getStatusBarHeight],
                                 width,
                                 height);
    self.view.backgroundColor = self.navBarView.backgroundColor;
    self.navBarView.frame = CGRectMake(insets.left, 0., width - insets.left - insets.right, height);
    [self.delegate toolbarLayoutDidChange:self animated:animated];
}

- (void) setFilter:(OAPOIUIFilter *)filter
{
    _filter = filter;
}

- (IBAction)backPress:(id)sender
{
    if (self.searchDelegate)
        [self.searchDelegate searchToolbarOpenSearch:_filter];
}

- (IBAction)titlePress:(id)sender
{
    if (self.searchDelegate)
        [self.searchDelegate searchToolbarOpenSearch:_filter];
}

- (void)listPress:(id)sender
{
    if ([(id)self.searchDelegate respondsToSelector:@selector(searchToolbarToggleList)])
        [self.searchDelegate searchToolbarToggleList];
}

- (void)keepPress:(id)sender
{
    if ([(id)self.searchDelegate respondsToSelector:@selector(searchToolbarKeepOnMap)])
        [self.searchDelegate searchToolbarKeepOnMap];
}

- (IBAction)closePress:(id)sender
{
    if (self.searchDelegate)
        [self.searchDelegate searchToolbarClose];
}

@end
