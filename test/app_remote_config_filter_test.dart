import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/app_remote_config_service.dart';

void main() {
  group('AppRemoteConfig', () {
    test('parses announcement and donate payloads from API JSON', () {
      final config = AppRemoteConfig.fromJson({
        'announcement': {
          'id': 'hello-2026',
          'enabled': true,
          'title': 'Server message',
          'message': 'A clear message for users',
          'cta_enabled': true,
          'cta_label': 'Donate',
          'cta_url': 'https://example.test/donate',
          'starts_at': '2026-05-01T00:00:00Z',
          'ends_at': '2026-06-01T00:00:00Z',
          'min_version': '4.5.0',
          'priority': 'high',
        },
        'donate': {
          'enabled': true,
          'title': 'Support Mornye',
          'message': 'Help cover infrastructure.',
          'methods': [
            {
              'id': 'kofi',
              'title': 'Ko-fi',
              'subtitle': 'ko-fi.com/example',
              'url': 'https://ko-fi.com/example',
              'icon': 'kofi',
              'color': '#FF5E5B',
            },
            {
              'id': 'wallet',
              'title': 'USDT',
              'subtitle': 'TRC20',
              'wallet_address': 'T123',
              'icon': 'wallet',
              'color': '0xFF26A17B',
            },
          ],
          'supporters': ['Alice', 'Bob'],
          'notices': ['No paywalls'],
        },
      });

      expect(config.announcements.single.id, 'hello-2026');
      expect(config.announcements.single.hasCta, isTrue);
      expect(
        config.announcements.single.isActive(
          now: DateTime.utc(2026, 5, 11),
          currentVersion: '4.5.1',
        ),
        isTrue,
      );
      expect(config.donate.title, 'Support Mornye');
      expect(config.donate.methods, hasLength(2));
      expect(config.donate.methods.first.color, 0xFFFF5E5B);
      expect(config.donate.methods.last.isWallet, isTrue);
      expect(config.donate.supporters, ['Alice', 'Bob']);
      expect(config.donate.notices, ['No paywalls']);
    });

    test('reads a list of messages in its order and each of them once', () {
      Map<String, Object?> message(String id) => {
        'id': id,
        'title': 'Title',
        'message': 'Message',
      };
      final config = AppRemoteConfig.fromJson({
        'announcement': message('single'),
        'announcements': [
          message('b'),
          'not a message',
          message('a'),
          message('b'),
          for (var i = 0; i < 9; i++) message('more-$i'),
        ],
      });

      expect(
        [for (final message in config.announcements) message.id],
        ['b', 'a', 'more-0', 'more-1', 'more-2'],
      );
    });

    group('buttons', () {
      const link = {'label': 'Read', 'url': 'https://example.test/news'};
      List<String?> labels(
        List<Object?> buttons, {
        bool dismissible = true,
        bool stuck = false,
      }) => [
        for (final button in RemoteAnnouncement.fromJson({
          'id': 'notice',
          'title': 'Notice',
          'message': 'Message',
          'dismissible': dismissible,
          'buttons': buttons,
        }).buttonsWhere((page) => page == 'donate', stuck: stuck))
          button.closes ? 'close ${button.label}' : button.label,
      ];

      test('keep the order they are sent in, three at most', () {
        expect(
          labels([
            {'label': 'Later'},
            link,
            {'label': 'Support', 'page': 'donate'},
            {'label': 'One too many', 'page': 'donate'},
          ]),
          ['close Later', 'Read', 'Support'],
        );
      });

      test('that lead nowhere are left out', () {
        expect(
          labels([
            {'label': 'Page of a later version', 'page': 'unknown'},
            {'label': 'Other', 'url': 'javascript:alert(1)'},
            {'url': 'https://example.test/no-label'},
            {...link, 'page': 'unknown'},
          ]),
          ['Read', 'close null'],
        );
      });

      test('always leave a way out', () {
        expect(labels([link]), ['Read', 'close null']);
        expect(labels([link, link, link]), ['Read', 'Read', 'close null']);
        // The link itself ends a message that wants an answer.
        expect(labels([link], dismissible: false), ['Read']);
        expect(labels([link], dismissible: false, stuck: true), hasLength(2));
        expect(
          labels([
            {...link, 'keeps_open': true},
          ], dismissible: false),
          ['Read', 'close null'],
        );
      });
    });

    test('requires enabled announcement CTA with label and url', () {
      final disabledCta = RemoteAnnouncement.fromJson({
        'id': 'notice',
        'title': 'Notice',
        'message': 'No button',
        'cta_label': 'Open',
        'cta_url': 'https://api.zarz.moe',
      });
      final missingLabel = RemoteAnnouncement.fromJson({
        'id': 'notice',
        'title': 'Notice',
        'message': 'No button',
        'cta_enabled': true,
        'cta_url': 'https://example.test',
      });
      final enabledCta = RemoteAnnouncement.fromJson({
        'id': 'notice',
        'title': 'Notice',
        'message': 'With button',
        'cta_enabled': true,
        'cta_label': 'Read More',
        'cta_url': 'https://example.test',
      });

      expect(disabledCta.hasCta, isFalse);
      expect(missingLabel.hasCta, isFalse);
      expect(enabledCta.hasCta, isTrue);
      expect(enabledCta.ctaLabel, 'Read More');
    });

    test('filters inactive announcements by window and app version', () {
      final announcement = RemoteAnnouncement.fromJson({
        'id': 'future',
        'title': 'Future',
        'message': 'Not yet',
        'starts_at': '2026-06-01T00:00:00Z',
        'min_version': '4.6.0',
      });

      expect(
        announcement.isActive(
          now: DateTime.utc(2026, 5, 11),
          currentVersion: '4.5.1',
        ),
        isFalse,
      );
      expect(
        announcement.isActive(
          now: DateTime.utc(2026, 6, 2),
          currentVersion: '4.5.1',
        ),
        isFalse,
      );
      expect(
        announcement.isActive(
          now: DateTime.utc(2026, 6, 2),
          currentVersion: '4.6.0',
        ),
        isTrue,
      );
    });
  });
}
