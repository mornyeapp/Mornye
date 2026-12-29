import 'dart:collection';

/// Tracks reads so a large collection can distinguish visiting visible rows
/// from walking all the songs, independently of test machine speed.
class CountingList<T> extends ListBase<T> {
  CountingList(this._items);

  final List<T> _items;
  int reads = 0;

  @override
  int get length => _items.length;

  @override
  set length(int value) => throw UnsupportedError('immutable');

  @override
  T operator [](int index) {
    reads++;
    return _items[index];
  }

  @override
  void operator []=(int index, T value) => throw UnsupportedError('immutable');
}
