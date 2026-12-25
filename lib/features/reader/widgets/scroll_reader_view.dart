import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show ItemExtentBuilder, RenderSliverList, SliverGeometry;

/// 上下滚动（条漫模式）：纵向连续拼页，按滚动比例估算当前页。
class ScrollReaderView extends StatelessWidget {
  const ScrollReaderView({
    required this.controller,
    required this.total,
    required this.itemBuilder,
    required this.onPageChanged,
    super.key,
    this.physics,
    this.itemCount,
    this.footerExtent = 0,
    this.itemExtent,
    this.itemExtentBuilder,
    this.pageAtOffset,
    this.padding,
  });

  final ScrollController controller;
  final int total;

  /// 列表项数量：默认等于 [total]；阅读器会在末尾多挂一个「结束页」。
  ///
  /// 页码估算始终按 [total] 算，多出来的末尾项不会被当成正文页。
  final int? itemCount;

  /// 末尾结束页的固定高度（逻辑像素）。
  ///
  /// 页码比例按「正文可滚动高度 = maxScrollExtent - footerExtent」计算，
  /// 这样结束页不会被折算成一个额外的正文页；滚到结束页时页码稳定停在 total。
  final double footerExtent;

  /// PDF 每页占一个视口，使尚未渲染的页面也有确定的滚动位置。
  final double? itemExtent;
  final ItemExtentBuilder? itemExtentBuilder;
  final EdgeInsetsGeometry? padding;

  /// Maps known item extents to a one-based position, including the footer
  /// when the caller gives it a position of its own.
  final int Function(double pixels)? pageAtOffset;

  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int> onPageChanged;

  /// 缩放中传 [NeverScrollableScrollPhysics]：避免双指拖动同时翻页。
  final ScrollPhysics? physics;

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical || notification.depth != 0) {
      return false;
    }
    if (pageAtOffset case final resolve?) {
      onPageChanged(resolve(notification.metrics.pixels));
      return false;
    }
    if (total <= 1) return false;
    final contentExtent = math.max(
      0.0,
      notification.metrics.maxScrollExtent - footerExtent,
    );
    if (contentExtent <= 0) return false;
    final ratio = (notification.metrics.pixels / contentExtent).clamp(0.0, 1.0);
    final page = (ratio * (total - 1)).round() + 1;
    onPageChanged(math.min(math.max(page, 1), total));
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: _ReaderList(
        controller: controller,
        itemCount: itemCount ?? total,
        itemExtent: itemExtent,
        itemExtentBuilder: itemExtentBuilder,
        padding: padding,
        physics: physics ?? const ClampingScrollPhysics(),
        itemBuilder: itemBuilder,
      ),
    );
  }
}

class _ReaderList extends ListView {
  _ReaderList({
    required super.controller,
    required super.itemCount,
    required super.itemExtent,
    required super.itemExtentBuilder,
    required super.padding,
    required super.physics,
    required super.itemBuilder,
  }) : super.builder();

  @override
  Widget buildChildLayout(BuildContext context) {
    if (itemExtent != null || itemExtentBuilder != null) {
      return super.buildChildLayout(context);
    }
    return _AnchoredSliverList(delegate: childrenDelegate);
  }
}

class _AnchoredSliverList extends SliverList {
  const _AnchoredSliverList({required super.delegate});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderAnchoredList(childManager: context as SliverMultiBoxAdaptorElement);
}

class _RenderAnchoredList extends RenderSliverList {
  _RenderAnchoredList({required super.childManager});

  @override
  void performLayout() {
    // 先测量视口上方仍在缓存区的页。直接布局整个列表可能会让变高的
    // 图片挤走当前页，导致当前页在计算补偿前就已被回收。
    final box = constraints.asBoxConstraints();
    var delta = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final top = childScrollOffset(child);
      if (top == null || !child.hasSize) break;
      final oldHeight = child.size.height;
      if (top + oldHeight > constraints.scrollOffset) break;
      child.layout(box, parentUsesSize: true);
      delta += child.size.height - oldHeight;
    }
    if (delta != 0) {
      // 由视口在同一帧修正并重新布局，保留拖动及惯性滚动。
      geometry = SliverGeometry(scrollOffsetCorrection: delta);
      return;
    }
    super.performLayout();
  }
}
