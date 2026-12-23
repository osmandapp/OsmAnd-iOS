//
//  OASearchToolbarViewController.h
//  OsmAnd
//
//  Created by Alexey Kulish on 06/02/2017.
//  Copyright © 2017 OsmAnd. All rights reserved.
//

#import "OAToolbarViewController.h"

@class OAPOIUIFilter;

@protocol OASearchToolbarViewControllerProtocol
@required

- (void)searchToolbarOpenSearch:(OAPOIUIFilter *)filter;
- (void)searchToolbarClose;

@optional

- (void)searchToolbarToggleList;
- (void)searchToolbarKeepOnMap;

@end

@interface OASearchToolbarViewController : OAToolbarViewController

@property (weak, nonatomic) IBOutlet UIButton *titleButton;
@property (weak, nonatomic) IBOutlet UIButton *backButton;
@property (weak, nonatomic) IBOutlet UIButton *closeButton;

@property (nonatomic) NSString *toolbarTitle;
@property (nonatomic) BOOL listButtonVisible;
@property (nonatomic) BOOL keepButtonVisible;

@property (weak, nonatomic) id<OASearchToolbarViewControllerProtocol> searchDelegate;

- (void)setFilter:(OAPOIUIFilter *)filter;

@end
