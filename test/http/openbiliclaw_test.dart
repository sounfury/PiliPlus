import 'package:PiliPlus/http/openbiliclaw.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OpenBiliClawHttp.normalizeBaseUrl', () {
    test('strips trailing slashes and web UI suffixes', () {
      expect(
        OpenBiliClawHttp.normalizeBaseUrl(
          'https://biliclaw.example.com/web/',
        ),
        'https://biliclaw.example.com',
      );
      expect(
        OpenBiliClawHttp.normalizeBaseUrl('https://biliclaw.example.com/m'),
        'https://biliclaw.example.com',
      );
      expect(
        OpenBiliClawHttp.normalizeBaseUrl(
          'http://127.0.0.1:8420/setup///',
        ),
        'http://127.0.0.1:8420',
      );
    });

    test('infers https for public hosts and http for local hosts', () {
      expect(
        OpenBiliClawHttp.normalizeBaseUrl('biliclaw.example.com'),
        'https://biliclaw.example.com',
      );
      expect(
        OpenBiliClawHttp.normalizeBaseUrl('192.168.1.10:8420'),
        'http://192.168.1.10:8420',
      );
      expect(
        OpenBiliClawHttp.normalizeBaseUrl('localhost:8420'),
        'http://localhost:8420',
      );
    });

    test('returns empty string for blank input', () {
      expect(OpenBiliClawHttp.normalizeBaseUrl('   '), '');
    });
  });

  group('OpenBiliClawVideoItemModel.tryFromOpenBiliClawJson', () {
    test('maps bilibili recommendation item fields accurately', () {
      final item = OpenBiliClawVideoItemModel.tryFromOpenBiliClawJson(
        <String, dynamic>{
          'id': 49,
          'bvid': 'BV18m421V7nL',
          'item_key': 'bilibili:BV18m421V7nL',
          'source_platform': 'bilibili',
          'title': '测试视频标题',
          'cover_url': '//i2.hdslb.com/bfs/archive/sample.jpg',
          'duration': 84,
          'published_at': '2024-07-01T12:45:33Z',
          'up_mid': 244937198,
          'up_name': '测试UP主',
          'view_count': 211247,
          'like_count': 19747,
          'danmaku_count': 146,
          'topic_label': '少女乐队名场面',
          'expression': '这是一段完整的 AI 推荐理由',
        },
      );

      expect(item, isNotNull);
      expect(item!.goto, 'av');
      expect(item.bvid, 'BV18m421V7nL');
      expect(item.aid, isNotNull);
      expect(item.cover, 'https://i2.hdslb.com/bfs/archive/sample.jpg');
      expect(item.title, '测试视频标题');
      expect(item.duration, 84);
      expect(item.pubdate, 1719837933);
      expect(item.owner.mid, 244937198);
      expect(item.owner.name, '测试UP主');
      expect(item.stat.view, 211247);
      expect(item.stat.like, 19747);
      expect(item.stat.danmu, 146);
      expect(item.rcmdReason, '少女乐队名场面');
      expect(item.expression, '这是一段完整的 AI 推荐理由');
      expect(item.recommendationId, 49);
      expect(item.itemKey, 'bilibili:BV18m421V7nL');
    });

    test('skips non-bilibili items and invalid bvids', () {
      expect(
        OpenBiliClawVideoItemModel.tryFromOpenBiliClawJson(<String, dynamic>{
          'source_platform': 'youtube',
          'bvid': 'dQw4w9WgXcQ',
        }),
        isNull,
      );
      expect(
        OpenBiliClawVideoItemModel.tryFromOpenBiliClawJson(<String, dynamic>{
          'source_platform': 'bilibili',
          'bvid': '',
        }),
        isNull,
      );
    });
  });
}
