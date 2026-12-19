#import "MornyeFlutterViewController.h"
#include "MornyeSemantics.h"

#include <cassert>

@interface FlutterViewController (TestSemantics)
- (void)notifySemanticsEnabledChanged;
- (void)updateSemantics:(const FlutterSemanticsUpdate2*)update;
@end

// Use the actual FlutterMacOS accessibility bridge, without a running Dart
// isolate or changing VoiceOver on the machine running this test.
@interface TestEngine : FlutterEngine
@property(nonatomic) BOOL semanticsEnabled;
@property(nonatomic) int starts;
@end

@implementation TestEngine
- (void)setSemanticsEnabled:(BOOL)enabled {
  _semanticsEnabled = enabled;
  if (enabled) self.starts++;
  [self.viewController notifySemanticsEnabledChanged];
}
@end

static FlutterSemanticsNode2 Node(int32_t id) {
  static FlutterSemanticsFlags flags = {};
  FlutterSemanticsNode2 node = {};
  node.struct_size = sizeof(node);
  node.id = id;
  node.flags2 = &flags;
  node.transform.scaleX = node.transform.scaleY = node.transform.pers2 = 1;
  return node;
}

int main() {
  @autoreleasepool {
    assert([FlutterEngine instancesRespondToSelector:NSSelectorFromString(@"semanticsEnabled")]);
    assert([FlutterEngine instancesRespondToSelector:NSSelectorFromString(@"setSemanticsEnabled:")]);
    assert([FlutterViewController instancesRespondToSelector:@selector(updateSemantics:)]);
    assert([FlutterViewController instancesRespondToSelector:@selector(notifySemanticsEnabledChanged)]);
    TestEngine* engine = [[TestEngine alloc] initWithName:@"semantics-test" project:nil];
    auto* controller = [[MornyeFlutterViewController alloc] initWithEngine:engine
                                                                   nibName:nil
                                                                    bundle:nil];
    engine.semanticsEnabled = YES;
    auto root = Node(0);
    auto panel = Node(1);
    auto slider = Node(2);
    int32_t panelID[] = {1};
    int32_t sliderID[] = {2};
    int32_t rootID[] = {0};
    root.child_count = 1;
    root.children_in_traversal_order = panelID;
    auto send = [&](std::vector<FlutterSemanticsNode2*> nodes) {
      FlutterSemanticsUpdate2 update = {};
      update.struct_size = sizeof(update);
      update.node_count = nodes.size();
      update.nodes = nodes.data();
      [controller updateSemantics:&update];
    };

    // An overlay is detached when the first update arrives. Later its
    // traversal parent appears, followed by an ordinary leaf-only delta.
    send({&slider, &root, &panel});
    panel.child_count = 1;
    panel.children_in_traversal_order = sliderID;
    send({&panel, &slider});
    slider.label = "Volume";
    send({&slider});
    assert(engine.starts == 1);

    // A new bridge must never assign a leaf as root. Pending stale
    // updates should cause one refresh, then a full tree works again.
    engine.semanticsEnabled = NO;
    send({&slider});
    assert(!engine.semanticsEnabled);
    engine.semanticsEnabled = YES;
    send({&slider});
    send({&slider});
    assert(engine.starts == 3);
    send({&slider, &panel, &root});
    send({&slider});
    assert(engine.starts == 3);

    // Never forward the Flutter root as a child, even on an incremental update.
    panel.children_in_traversal_order = rootID;
    send({&panel});
    assert(engine.starts == 4 && engine.semanticsEnabled);
    panel.child_count = 0;
    send({&root, &panel});
    // A reference to a forgotten child needs a complete snapshot.
    panel.child_count = 1;
    panel.children_in_traversal_order = sliderID;
    send({&panel});
    assert(engine.starts == 5 && engine.semanticsEnabled);
    send({&root, &panel, &slider});
    assert(engine.starts == 5);

    // Move the slider out of the panel with a complete update, then
    // repeat the reverse move without the required slider update.
    int32_t siblings[] = {1, 2};
    root.children_in_traversal_order = siblings;
    root.child_count = 2;
    panel.child_count = 0;
    send({&root, &panel, &slider});
    assert(engine.starts == 5);
    root.child_count = 1;
    panel.child_count = 1;
    send({&root, &panel});
    assert(engine.starts == 6);
    send({&root, &panel, &slider});
    assert(engine.starts == 6);
    [engine shutDownEngine];
  }
}
