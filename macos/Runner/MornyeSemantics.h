#pragma once

#include <algorithm>
#include <cstdint>
#include <unordered_map>
#include <unordered_set>
#include <vector>

// Keep the embedder's C handle distinct from the FlutterEngine ObjC class.
#define FLUTTER_API_SYMBOL_PREFIX Mornye
#include "embedder.h"
#undef FLUTTER_API_SYMBOL_PREFIX

// Flutter #175041, Mornye #1116. The macOS bridge chooses a root from
// its first batch. An orphan (e.g. an overlay without its traversal
// parent) can become that root and later be reparented despite having
// no parent. Only pass the tree reachable from Flutter's real root, 0.
// Retain IDs only. The engine owns every pointer in an update.
class MornyeSemantics {
 public:
  void Reset() { children_.clear(); }

  // On a malformed tree the caller must request a fresh snapshot.
  bool Prepare(FlutterSemanticsUpdate2& update,
               std::vector<FlutterSemanticsNode2*>& visible) {
    visible.clear();
    bool changed = false;
    for (size_t i = 0; i < update.node_count; ++i) {
      const auto& node = *update.nodes[i];
      const auto entry = children_.find(node.id);
      if (entry != children_.end()) {
        const auto& previous = entry->second.ids;
        if (previous.size() == node.child_count &&
            std::equal(previous.begin(), previous.end(), node.children_in_traversal_order)) {
          continue;
        }
      }
      changed = true;
      auto& children = children_[node.id].ids;
      children.clear();
      if (node.child_count != 0) {
        const auto* first = node.children_in_traversal_order;
        children.assign(first, first + node.child_count);
      }
    }
    // Label, focus, scroll and value changes preserve the previous tree.
    if (!changed) return true;

    std::unordered_set<int32_t> updated;
    for (size_t i = 0; i < update.node_count; ++i) {
      updated.insert(update.nodes[i]->id);
    }
    struct Visit {
      int32_t id;
      int32_t parent;
      bool moved;
    };
    std::unordered_set<int32_t> reachable;
    std::vector<Visit> pending{{0, -1, false}};
    while (!pending.empty()) {
      const auto visit = pending.back();
      pending.pop_back();
      const auto found = children_.find(visit.id);
      // Reject missing children, cycles (including root as child) and
      // nodes that two parents claim in the same frame.
      if (found == children_.end() || !reachable.insert(visit.id).second) {
        Reset();
        return false;
      }
      // AXTree removes a moved subtree before adding it at the new
      // location. The delta must describe the entire subtree again.
      auto& node = found->second;
      const bool moved = visit.moved || (node.parent != -1 && node.parent != visit.parent);
      if (moved && !updated.count(visit.id)) {
        Reset();
        return false;
      }
      node.parent = visit.parent;
      for (const auto child : node.ids) {
        pending.push_back({child, visit.id, moved});
      }
    }
    if (reachable.size() == children_.size()) return true;

    for (auto it = children_.begin(); it != children_.end();) {
      if (reachable.count(it->first)) {
        ++it;
      } else {
        it = children_.erase(it);
      }
    }
    for (size_t i = 0; i < update.node_count; ++i) {
      if (reachable.count(update.nodes[i]->id)) visible.push_back(update.nodes[i]);
    }
    update.node_count = visible.size();
    update.nodes = visible.data();
    return true;
  }

 private:
  struct Children {
    int32_t parent = -1;
    std::vector<int32_t> ids;
  };
  std::unordered_map<int32_t, Children> children_;
};
