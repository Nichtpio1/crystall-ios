#import <QuickLook/QuickLook.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "FolderBrowserViewController.h"
#import "UIKit+hook.h"
#import "utils.h"

@interface FolderBrowserItem : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic) BOOL isDirectory;
@property(nonatomic) unsigned long long size;
@property(nonatomic) NSDate *modified;
@property(nonatomic) NSInteger childCount;
@end

@implementation FolderBrowserItem
@end

@interface FolderBrowserViewController () <UIDocumentPickerDelegate, QLPreviewControllerDataSource>
@property(nonatomic, copy) NSString *path;
@property(nonatomic, copy) NSString *highlight;
@property(nonatomic) NSArray<FolderBrowserItem *> *items;
@property(nonatomic) NSURL *previewURL;
@property(nonatomic) UILabel *countLabel;
@end

@implementation FolderBrowserViewController

#pragma mark - Opening

+ (NSString *)localPathFrom:(NSString *)target {
    NSString *path = [target stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([path hasPrefix:@"file:"]) {
        NSURL *url = [NSURL URLWithString:path];
        if (url.isFileURL && url.path.length > 0) {
            path = url.path;
        } else {
            path = [path substringFromIndex:5];
            path = path.stringByRemovingPercentEncoding ?: path;
        }
    }
    if (![path hasPrefix:@"/"]) {
        return nil;
    }
    return path.stringByStandardizingPath;
}

+ (BOOL)presentForPath:(NSString *)target {
    NSString *path = [self localPathFrom:target];
    BOOL isDirectory = NO;
    if (!path || ![NSFileManager.defaultManager fileExistsAtPath:path isDirectory:&isDirectory]) {
        return NO;
    }
    NSString *folder = isDirectory ? path : path.stringByDeletingLastPathComponent;
    FolderBrowserViewController *browser = [[self alloc] initWithPath:folder
        highlight:isDirectory ? nil : path.lastPathComponent];

    UIViewController *top = UIWindow.mainWindow.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
        top = top.presentedViewController;
    }
    if (!top) {
        return NO;
    }
    // Already showing a folder: switch it to the new one
    if ([top isKindOfClass:UINavigationController.class] &&
        [((UINavigationController *)top).viewControllers.firstObject isKindOfClass:self]) {
        [(UINavigationController *)top setViewControllers:@[browser] animated:NO];
        return YES;
    }
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:browser];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    nav.preferredContentSize = CGSizeMake(620, 700);
    nav.toolbarHidden = NO;
    [top presentViewController:nav animated:YES completion:nil];
    return YES;
}

- (instancetype)initWithPath:(NSString *)path highlight:(NSString *)fileName {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    self.path = path;
    self.highlight = fileName;
    self.title = path.lastPathComponent;
    self.items = @[];
    return self;
}

#pragma mark - View

- (void)viewDidLoad {
    [super viewDidLoad];

    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
        target:self action:@selector(close)];
    NSMutableArray<UIMenuElement *> *more = [NSMutableArray new];
    __weak FolderBrowserViewController *weakSelf = self;
    [more addObject:[UIAction actionWithTitle:localize(@"files.new_folder", nil)
        image:[UIImage systemImageNamed:@"folder.badge.plus"] identifier:nil
        handler:^(UIAction *action) { [weakSelf askNewFolder]; }]];
    if ([UIApplication.sharedApplication canOpenURL:[NSURL URLWithString:@"shareddocuments://"]]) {
        [more addObject:[UIAction actionWithTitle:localize(@"files.open_in_files", nil)
            image:[UIImage systemImageNamed:@"folder"] identifier:nil
            handler:^(UIAction *action) { [weakSelf openInFiles]; }]];
    }
    UIBarButtonItem *moreItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"]
        menu:[UIMenu menuWithTitle:@"" children:more]];
    self.navigationItem.rightBarButtonItems = @[done, moreItem];

    // Import, the main thing this window is for, sits in the bottom bar with its name on it
    UIButton *importButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [importButton setImage:[UIImage systemImageNamed:@"square.and.arrow.down"] forState:UIControlStateNormal];
    [importButton setTitle:[@" " stringByAppendingString:localize(@"files.import", nil)] forState:UIControlStateNormal];
    importButton.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    [importButton addTarget:self action:@selector(importFiles) forControlEvents:UIControlEventTouchUpInside];
    [importButton sizeToFit];
    self.countLabel = [UILabel new];
    self.countLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.countLabel.textColor = UIColor.secondaryLabelColor;
    UIBarButtonItem *flexible = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    self.toolbarItems = @[
        [[UIBarButtonItem alloc] initWithCustomView:importButton],
        flexible,
        [[UIBarButtonItem alloc] initWithCustomView:self.countLabel]
    ];

    self.refreshControl = [UIRefreshControl new];
    [self.refreshControl addTarget:self action:@selector(pulledToRefresh) forControlEvents:UIControlEventValueChanged];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setToolbarHidden:NO animated:animated];
    [self reload];
}

- (void)close {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

- (void)pulledToRefresh {
    [self reload];
    [self.refreshControl endRefreshing];
}

#pragma mark - Contents

- (void)reload {
    NSArray<NSURLResourceKey> *keys = @[NSURLIsDirectoryKey, NSURLFileSizeKey, NSURLContentModificationDateKey];
    NSArray<NSURL *> *urls = [NSFileManager.defaultManager contentsOfDirectoryAtURL:[NSURL fileURLWithPath:self.path]
        includingPropertiesForKeys:keys options:NSDirectoryEnumerationSkipsHiddenFiles error:nil] ?: @[];
    NSMutableArray<FolderBrowserItem *> *items = [NSMutableArray arrayWithCapacity:urls.count];
    for (NSURL *url in urls) {
        NSDictionary<NSURLResourceKey, id> *values = [url resourceValuesForKeys:keys error:nil];
        FolderBrowserItem *item = [FolderBrowserItem new];
        item.name = url.lastPathComponent;
        item.isDirectory = [values[NSURLIsDirectoryKey] boolValue];
        item.size = [values[NSURLFileSizeKey] unsignedLongLongValue];
        item.modified = values[NSURLContentModificationDateKey];
        if (item.isDirectory) {
            item.childCount = [NSFileManager.defaultManager contentsOfDirectoryAtPath:url.path error:nil].count;
        }
        [items addObject:item];
    }
    [items sortUsingComparator:^NSComparisonResult(FolderBrowserItem *a, FolderBrowserItem *b) {
        if (a.isDirectory != b.isDirectory) {
            return a.isDirectory ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a.name localizedStandardCompare:b.name];
    }];
    self.items = items;
    [self.tableView reloadData];
    [self updateEmptyState];

    self.countLabel.text = [self countText:items.count];
    [self.countLabel sizeToFit];

    if (self.highlight) {
        NSUInteger row = [items indexOfObjectPassingTest:^BOOL(FolderBrowserItem *item, NSUInteger idx, BOOL *stop) {
            return [item.name isEqualToString:self.highlight];
        }];
        self.highlight = nil;
        if (row != NSNotFound) {
            NSIndexPath *indexPath = [NSIndexPath indexPathForRow:row inSection:0];
            [self.tableView selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionMiddle];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self.tableView deselectRowAtIndexPath:indexPath animated:YES];
            });
        }
    }
}

- (NSString *)countText:(NSUInteger)count {
    if (count == 1) {
        return localize(@"files.item", nil);
    }
    return [NSString stringWithFormat:localize(@"files.items", nil), (long)count];
}

- (void)updateEmptyState {
    if (self.items.count > 0) {
        self.tableView.backgroundView = nil;
        return;
    }
    UILabel *label = [UILabel new];
    label.numberOfLines = 0;
    label.textAlignment = NSTextAlignmentCenter;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:localize(@"files.empty", nil)
        attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold],
                     NSForegroundColorAttributeName: UIColor.secondaryLabelColor}];
    [text appendAttributedString:[[NSAttributedString alloc]
        initWithString:[@"\n" stringByAppendingString:localize(@"files.empty.hint", nil)]
        attributes:@{NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline],
                     NSForegroundColorAttributeName: UIColor.tertiaryLabelColor}]];
    label.attributedText = text;
    self.tableView.backgroundView = label;
}

- (NSString *)itemPath:(FolderBrowserItem *)item {
    return [self.path stringByAppendingPathComponent:item.name];
}

+ (NSString *)symbolForItem:(FolderBrowserItem *)item {
    if (item.isDirectory) {
        return @"folder.fill";
    }
    NSString *ext = item.name.pathExtension.lowercaseString;
    if ([@[@"jar", @"zip", @"mrpack", @"7z", @"rar", @"gz", @"tar"] containsObject:ext]) {
        return @"shippingbox";
    }
    if ([@[@"json", @"json5", @"toml", @"cfg", @"conf", @"properties", @"txt", @"log", @"mcmeta", @"yml", @"yaml", @"ini", @"md"] containsObject:ext]) {
        return @"doc.text";
    }
    UTType *type = ext.length ? [UTType typeWithFilenameExtension:ext] : nil;
    if ([type conformsToType:UTTypeAudio]) return @"music.note";
    if ([type conformsToType:UTTypeMovie]) return @"film";
    if ([type conformsToType:UTTypeImage]) return @"photo";
    if ([type conformsToType:UTTypeArchive]) return @"shippingbox";
    if ([type conformsToType:UTTypeText]) return @"doc.text";
    return @"doc";
}

- (NSString *)detailForItem:(FolderBrowserItem *)item {
    static NSDateFormatter *dateFormatter;
    if (!dateFormatter) {
        dateFormatter = [NSDateFormatter new];
        dateFormatter.dateStyle = NSDateFormatterMediumStyle;
        dateFormatter.timeStyle = NSDateFormatterShortStyle;
        dateFormatter.doesRelativeDateFormatting = YES;
    }
    NSString *first = item.isDirectory ? [self countText:item.childCount]
        : [NSByteCountFormatter stringFromByteCount:(long long)item.size countStyle:NSByteCountFormatterCountStyleFile];
    if (!item.modified) {
        return first;
    }
    return [NSString stringWithFormat:@"%@ · %@", first, [dateFormatter stringFromDate:item.modified]];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    // Where this is, from Crystall's own folder on
    NSString *home = getenv("AME_HOME") ? @(getenv("AME_HOME")).stringByStandardizingPath : nil;
    NSString *shown = self.path;
    if (home.length && [shown hasPrefix:home] && shown.length > home.length) {
        shown = [shown substringFromIndex:home.length + 1];
    }
    return [shown stringByReplacingOccurrencesOfString:@"/" withString:@" › "];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"item"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"item"];
    }
    FolderBrowserItem *item = self.items[indexPath.row];
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = item.name;
    content.textProperties.numberOfLines = 2;
    content.textProperties.lineBreakMode = NSLineBreakByTruncatingMiddle;
    content.secondaryText = [self detailForItem:item];
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.image = [UIImage systemImageNamed:[FolderBrowserViewController symbolForItem:item]];
    content.imageProperties.tintColor = item.isDirectory ? nil : UIColor.secondaryLabelColor;
    content.imageProperties.reservedLayoutSize = CGSizeMake(32, 32);
    content.imageProperties.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithPointSize:20];
    cell.contentConfiguration = content;
    cell.accessoryType = item.isDirectory ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    FolderBrowserItem *item = self.items[indexPath.row];
    if (item.isDirectory) {
        FolderBrowserViewController *sub = [[FolderBrowserViewController alloc] initWithPath:[self itemPath:item] highlight:nil];
        [self.navigationController pushViewController:sub animated:YES];
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self preview:item];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    FolderBrowserItem *item = self.items[indexPath.row];
    __weak FolderBrowserViewController *weakSelf = self;
    UIContextualAction *delete = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
        title:localize(@"files.delete", nil)
        handler:^(UIContextualAction *action, UIView *sourceView, void (^completion)(BOOL)) {
            [weakSelf askDelete:item];
            completion(NO);
        }];
    delete.image = [UIImage systemImageNamed:@"trash"];
    UISwipeActionsConfiguration *config = [UISwipeActionsConfiguration configurationWithActions:@[delete]];
    config.performsFirstActionWithFullSwipe = NO;
    return config;
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point {
    FolderBrowserItem *item = self.items[indexPath.row];
    __weak FolderBrowserViewController *weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil
        actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        NSMutableArray<UIMenuElement *> *actions = [NSMutableArray new];
        if (!item.isDirectory) {
            [actions addObject:[UIAction actionWithTitle:localize(@"files.preview", nil)
                image:[UIImage systemImageNamed:@"eye"] identifier:nil
                handler:^(UIAction *action) { [weakSelf preview:item]; }]];
        }
        [actions addObject:[UIAction actionWithTitle:localize(@"files.share", nil)
            image:[UIImage systemImageNamed:@"square.and.arrow.up"] identifier:nil
            handler:^(UIAction *action) { [weakSelf share:item fromRow:indexPath]; }]];
        [actions addObject:[UIAction actionWithTitle:localize(@"files.rename", nil)
            image:[UIImage systemImageNamed:@"pencil"] identifier:nil
            handler:^(UIAction *action) { [weakSelf askRename:item]; }]];
        UIAction *delete = [UIAction actionWithTitle:localize(@"files.delete", nil)
            image:[UIImage systemImageNamed:@"trash"] identifier:nil
            handler:^(UIAction *action) { [weakSelf askDelete:item]; }];
        delete.attributes = UIMenuElementAttributesDestructive;
        [actions addObject:delete];
        return [UIMenu menuWithTitle:@"" children:actions];
    }];
}

#pragma mark - Actions

- (void)importFiles {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc]
        initForOpeningContentTypes:@[UTTypeItem] asCopy:YES];
    picker.allowsMultipleSelection = YES;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (NSString *)freePathForName:(NSString *)name {
    NSString *path = [self.path stringByAppendingPathComponent:name];
    NSString *base = name.stringByDeletingPathExtension;
    NSString *ext = name.pathExtension;
    for (int i = 2; [NSFileManager.defaultManager fileExistsAtPath:path]; i++) {
        NSString *candidate = [NSString stringWithFormat:@"%@ %d", base, i];
        if (ext.length) {
            candidate = [candidate stringByAppendingPathExtension:ext];
        }
        path = [self.path stringByAppendingPathComponent:candidate];
    }
    return path;
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSMutableArray<NSString *> *failed = [NSMutableArray new];
    NSString *lastName = nil;
    for (NSURL *url in urls) {
        NSString *destination = [self freePathForName:url.lastPathComponent];
        NSURL *destinationURL = [NSURL fileURLWithPath:destination];
        NSError *error = nil;
        // The picker already made a copy for us, so moving it is enough
        if (![NSFileManager.defaultManager moveItemAtURL:url toURL:destinationURL error:&error] &&
            ![NSFileManager.defaultManager copyItemAtURL:url toURL:destinationURL error:&error]) {
            NSLog(@"[Files] Could not import %@: %@", url.lastPathComponent, error);
            [failed addObject:url.lastPathComponent];
            continue;
        }
        lastName = destination.lastPathComponent;
    }
    self.highlight = lastName;
    [self reload];
    if (failed.count > 0) {
        [self showError:[failed componentsJoinedByString:@"\n"] title:localize(@"files.error.import", nil)];
    }
}

- (void)preview:(FolderBrowserItem *)item {
    self.previewURL = [NSURL fileURLWithPath:[self itemPath:item]];
    QLPreviewController *preview = [QLPreviewController new];
    preview.dataSource = self;
    [self.navigationController pushViewController:preview animated:YES];
}

- (NSInteger)numberOfPreviewItemsInPreviewController:(QLPreviewController *)controller {
    return self.previewURL ? 1 : 0;
}

- (id<QLPreviewItem>)previewController:(QLPreviewController *)controller previewItemAtIndex:(NSInteger)index {
    return self.previewURL;
}

- (void)share:(FolderBrowserItem *)item fromRow:(NSIndexPath *)indexPath {
    UIActivityViewController *share = [[UIActivityViewController alloc]
        initWithActivityItems:@[[NSURL fileURLWithPath:[self itemPath:item]]] applicationActivities:nil];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:indexPath];
    share.popoverPresentationController.sourceView = cell ?: self.view;
    share.popoverPresentationController.sourceRect = cell ? cell.bounds : self.view.bounds;
    [self presentViewController:share animated:YES completion:nil];
}

- (void)askDelete:(FolderBrowserItem *)item {
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:[NSString stringWithFormat:localize(@"files.delete.title", nil), item.name]
        message:localize(@"files.delete.message", nil)
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"files.cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    __weak FolderBrowserViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"files.delete", nil) style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        NSError *error = nil;
        if (![NSFileManager.defaultManager removeItemAtPath:[weakSelf itemPath:item] error:&error]) {
            [weakSelf showError:error.localizedDescription title:localize(@"files.error", nil)];
        }
        [weakSelf reload];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)askName:(NSString *)title initial:(NSString *)initial done:(void (^)(NSString *name))done {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = initial;
        field.placeholder = localize(@"files.name", nil);
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:localize(@"files.cancel", nil) style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *name = [weakAlert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        // A plain name only, no paths
        if (name.length == 0 || [name containsString:@"/"] || [name isEqualToString:@"."] || [name isEqualToString:@".."]) {
            return;
        }
        done(name);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)askRename:(FolderBrowserItem *)item {
    __weak FolderBrowserViewController *weakSelf = self;
    [self askName:localize(@"files.rename", nil) initial:item.name done:^(NSString *name) {
        if ([name isEqualToString:item.name]) return;
        NSString *destination = [weakSelf.path stringByAppendingPathComponent:name];
        NSError *error = nil;
        if (![NSFileManager.defaultManager moveItemAtPath:[weakSelf itemPath:item] toPath:destination error:&error]) {
            [weakSelf showError:error.localizedDescription title:localize(@"files.error", nil)];
        }
        weakSelf.highlight = name;
        [weakSelf reload];
    }];
}

- (void)askNewFolder {
    __weak FolderBrowserViewController *weakSelf = self;
    [self askName:localize(@"files.new_folder", nil) initial:localize(@"files.new_folder", nil) done:^(NSString *name) {
        NSString *path = [weakSelf freePathForName:name];
        NSError *error = nil;
        if (![NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:NO attributes:nil error:&error]) {
            [weakSelf showError:error.localizedDescription title:localize(@"files.error", nil)];
        }
        weakSelf.highlight = path.lastPathComponent;
        [weakSelf reload];
    }];
}

- (void)openInFiles {
    NSString *encoded = [self.path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    NSURL *url = [NSURL URLWithString:[@"shareddocuments://" stringByAppendingString:encoded ?: self.path]];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)showError:(NSString *)message title:(NSString *)title {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
