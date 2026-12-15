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
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    
    [self.titleButton setTitle:self.toolbarTitle forState:UIControlStateNormal];
    [self setupListButton];
}

- (void)setupListButton
{
    CGRect closeFrame = self.closeButton.frame;
    _listButton = [UIButton buttonWithType:UIButtonTypeSystem];
    _listButton.frame = CGRectOffset(closeFrame, -closeFrame.size.width, 0.);
    _listButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin;
    _listButton.tintColor = [UIColor colorNamed:ACColorNameIconColorActive];
    [_listButton setImage:[UIImage templateImageNamed:ACImageNameIcCustomList] forState:UIControlStateNormal];
    _listButton.accessibilityLabel = OALocalizedString(@"shared_string_list");
    [_listButton addTarget:self action:@selector(listPress:) forControlEvents:UIControlEventTouchUpInside];
    [self.navBarView addSubview:_listButton];
    [self updateListButton];
}

- (void)setListButtonVisible:(BOOL)listButtonVisible
{
    _listButtonVisible = listButtonVisible;
    [self updateListButton];
}

- (void)updateListButton
{
    if (!_listButton)
        return;

    _listButton.hidden = !_listButtonVisible;
    UIView *trailingButton = _listButtonVisible ? _listButton : self.closeButton;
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

- (IBAction)closePress:(id)sender
{
    if (self.searchDelegate)
        [self.searchDelegate searchToolbarClose];
}

@end
