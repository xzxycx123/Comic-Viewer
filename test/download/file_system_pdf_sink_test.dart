import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:jm_comic/features/download/engine/pdf_sink.dart';

void main() {
  test('文件导出保留中文名称，重复导出不覆盖，file URI 可往返', () async {
    final root = await Directory.systemTemp.createTemp('comic-pdf-');
    addTearDown(() => root.delete(recursive: true));
    final sink = FileSystemPdfSink(root: root);
    const name = 'JM123 - 第 1 话 #1.pdf';
    final first = await sink.write(name, Uint8List.fromList([1, 2]));
    final second = await sink.write(name, Uint8List.fromList([3, 4]));
    expect(first.name, name);
    expect(second.name, 'JM123 - 第 1 话 #1 (2).pdf');
    expect(File.fromUri(Uri.parse(first.uri!)).path, first.path);
    expect(await File(first.path!).readAsBytes(), [1, 2]);
    expect(await File(second.path!).readAsBytes(), [3, 4]);
  });
}
