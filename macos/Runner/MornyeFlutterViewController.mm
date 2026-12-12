#import "MornyeFlutterViewController.h"
#include "MornyeSemantics.h"

// FlutterMacOS 3.50.2 sends these callbacks to its view controller.
// Review with the SDK pin until flutter/flutter#175041 is resolved.
@interface FlutterViewController (MornyeSemanticsCallbacks)
- (void)notifySemanticsEnabledChanged;
- (void)updateSemantics:(const FlutterSemanticsUpdate2*)update;
@end

@interface FlutterEngine (MornyeSemanticsState)
@property(nonatomic) BOOL semanticsEnabled;
@end

@implementation MornyeFlutterViewController {
  MornyeSemantics _tree;
  BOOL _awaitingSnapshot;
}

- (void)notifySemanticsEnabledChanged {
  _tree.Reset();
  _awaitingSnapshot = NO;
  [super notifySemanticsEnabledChanged];
}

- (void)updateSemantics:(const FlutterSemanticsUpdate2*)update {
  FlutterEngine* engine = self.engine;
  if (!engine.semanticsEnabled) return;

  FlutterSemanticsUpdate2 filtered = *update;
  std::vector<FlutterSemanticsNode2*> visible;
  if (!_tree.Prepare(filtered, visible)) {
    // A delta can race a new bridge when a window regains focus. Rebuild
    // the bridge and request a full tree once, never loop on a bad frame.
    if (!_awaitingSnapshot) {
      engine.semanticsEnabled = NO;
      engine.semanticsEnabled = YES;
      _awaitingSnapshot = YES;
    }
    return;
  }
  if (filtered.node_count != 0) _awaitingSnapshot = NO;
  [super updateSemantics:&filtered];
}

@end
