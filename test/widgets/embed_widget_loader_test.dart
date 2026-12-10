import 'package:material_ui/material_ui.dart';
import 'package:flutter_oembed/src/controllers/embed_controller.dart';
import 'package:flutter_oembed/src/controllers/embed_webview_driver.dart';
import 'package:flutter_oembed/src/core/embed_scope.dart';
import 'package:flutter_oembed/src/models/configs/embed_config.dart';
import 'package:flutter_oembed/src/models/configs/embed_provider_config.dart';
import 'package:flutter_oembed/src/models/core/embed_data.dart';
import 'package:flutter_oembed/src/models/core/embed_enums.dart';
import 'package:flutter_oembed/src/models/core/embed_strings.dart';
import 'package:flutter_oembed/src/models/core/embed_renderer.dart';
import 'package:flutter_oembed/src/models/params/social_embed_param.dart';
import 'package:flutter_oembed/src/utils/embed_errors.dart';
import 'package:flutter_oembed/src/widgets/embed_data_loader.dart';
import 'package:flutter_oembed/src/widgets/embed_webview.dart';
import 'package:flutter_oembed/src/widgets/embed_widget_loader.dart';
import 'package:flutter_oembed/src/widgets/tiktok_embed_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import '../fake_webview_platform.dart';
import '../helpers/fake_embed_service.dart';

EmbedController buildController({
  SocialEmbedParam? param,
  EmbedConfig? config,
}) {
  final controller = EmbedController(config: config);
  if (param != null) {
    controller.synchronize(
      contentKey: param,
      config: config,
    );
  }
  return controller;
}

void main() {
  final fakePlatform = FakeWebViewPlatform();

  setUpAll(() {
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
    WebViewPlatform.instance = fakePlatform;
  });

  group('EmbedWidgetLoader', () {
    setUp(() {
      fakePlatform.reset();
    });

    testWidgets('shows EmbedWebView when preloadedData is provided',
        (tester) async {
      final data = const EmbedData(
        type: 'rich',
        html: '<div>Preloaded</div>',
      );
      final param = SocialEmbedParam(
        url: 'https://example.com',
        embedType: EmbedType.other,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbedWidgetLoader(
              param: param,
              preloadedData: data,
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(EmbedWebView), findsOneWidget);
    });

    testWidgets(
        'shows EmbedWebView via EmbedDataLoader when controller embedData is provided',
        (tester) async {
      final data = const EmbedData(
        type: 'rich',
        html: '<div>Controller Data</div>',
      );
      final param = SocialEmbedParam(
        url: 'https://example.com',
        embedType: EmbedType.other,
      );
      final controller = EmbedController();
      controller.setEmbedData(data);

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EmbedWidgetLoader(
                param: param,
                controller: controller,
              ),
            ),
          ),
        );

        await tester.pump();
        expect(find.byType(EmbedWebView), findsOneWidget);
        expect(find.byType(EmbedDataLoader), findsOneWidget);
      } finally {
        controller.dispose();
      }
    });

    testWidgets('binds an externally supplied controller', (tester) async {
      final param = SocialEmbedParam(
        url: 'https://vimeo.com/22439234',
        embedType: EmbedType.vimeo,
      );
      final data = const EmbedData(
        type: 'video',
        html:
            '<iframe src="https://player.vimeo.com/video/22439234?api=1"></iframe>',
      );
      final controller = buildController(param: param);

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: EmbedWidgetLoader(
                param: param,
                preloadedData: data,
                controller: controller,
              ),
            ),
          ),
        );

        await tester.pump();
        expect(
          tester.widget<EmbedWebView>(find.byType(EmbedWebView)).controller,
          same(controller),
        );
      } finally {
        controller.dispose();
      }
    });

    testWidgets(
        'recreates the bound driver and matched rule when config changes',
        (tester) async {
      final param = SocialEmbedParam(
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        embedType: EmbedType.youtube,
      );
      final data = const EmbedData(
        type: 'video',
        html:
            '<iframe src="https://www.youtube.com/embed/dQw4w9WgXcQ"></iframe>',
      );
      final controller = buildController(
        param: param,
        config: const EmbedConfig(
          providers: EmbedProviderConfig(providers: []),
        ),
      );

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: EmbedScope(
              config: const EmbedConfig(
                providers: EmbedProviderConfig(providers: []),
              ),
              child: Scaffold(
                body: EmbedWidgetLoader(
                  param: param,
                  preloadedData: data,
                  controller: controller,
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        final initialDriver = controller.boundDriver as EmbedWebViewDriver;
        expect(controller.matchedProviderRule, isNull);

        await tester.pumpWidget(
          MaterialApp(
            home: EmbedScope(
              config: const EmbedConfig(),
              child: Scaffold(
                body: EmbedWidgetLoader(
                  param: param,
                  preloadedData: data,
                  controller: controller,
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        final refreshedDriver = controller.boundDriver as EmbedWebViewDriver;
        expect(refreshedDriver, isNot(same(initialDriver)));
        expect(controller.matchedProviderRule?.providerName, equals('YouTube'));
      } finally {
        controller.dispose();
      }
    });

    testWidgets('shows TikTokEmbedPlayer for TikTok v1', (tester) async {
      final param = SocialEmbedParam(
        url: 'https://www.tiktok.com/@user/video/123',
        embedType: EmbedType.tiktok_v1,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbedWidgetLoader(
              param: param,
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(TikTokEmbedPlayer), findsOneWidget);
    });

    testWidgets('didUpdateWidget replaces controller', (tester) async {
      final param1 = SocialEmbedParam(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          embedType: EmbedType.youtube);
      final param2 = SocialEmbedParam(
          url: 'https://www.youtube.com/watch?v=L_jWHffIx5E',
          embedType: EmbedType.youtube);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbedWidgetLoader(param: param1),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmbedWidgetLoader(param: param2),
          ),
        ),
      );

      await tester.pump();
    });

    testWidgets('didChangeDependencies updates scopeConfig', (tester) async {
      final param = SocialEmbedParam(
          url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
          embedType: EmbedType.youtube);

      await tester.pumpWidget(
        MaterialApp(
          home: EmbedScope(
            config: const EmbedConfig(facebookAppId: '1'),
            child: Scaffold(
              body: EmbedWidgetLoader(param: param),
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmbedScope(
            config: const EmbedConfig(facebookAppId: '2'),
            child: Scaffold(
              body: EmbedWidgetLoader(param: param),
            ),
          ),
        ),
      );

      await tester.pump();
    });

    testWidgets('shows EmbedWebView for iframe render mode', (tester) async {
      final param = SocialEmbedParam(
        url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
        embedType: EmbedType.youtube,
      );

      final config = const EmbedConfig(
        providers: EmbedProviderConfig(
          providerRenderModes: {'YouTube': EmbedRenderMode.iframe},
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmbedScope(
            config: config,
            child: Scaffold(
              body: EmbedWidgetLoader(
                param: param,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      expect(find.byType(EmbedWebView), findsOneWidget);
    });

    testWidgets('uses the configured embed service to resolve the renderer',
        (tester) async {
      final service = FakeEmbedService(
        resolveRenderResponse:
            const IframeRenderer('https://example.com/custom-iframe'),
      );
      final config = EmbedConfig(embedService: service);
      final param = SocialEmbedParam(
        url: 'https://example.com/custom',
        embedType: EmbedType.other,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: EmbedScope(
            config: config,
            child: Scaffold(
              body: EmbedWidgetLoader(param: param),
            ),
          ),
        ),
      );

      await tester.pump();

      expect(service.resolveRenderCallCount, 1);
      expect(service.lastResolveRenderConfig, same(config));
      expect(find.byType(EmbedWebView), findsOneWidget);
    });

    testWidgets(
        'fetched oEmbed data does not remount the WebView during handoff',
        (tester) async {
      final service = FakeEmbedService(
        getResultResponse: const EmbedData(
          type: 'rich',
          html: '<div>Fetched</div>',
          providerUrl: 'https://example.com',
        ),
      );
      final controller = EmbedController();
      final param = SocialEmbedParam(
        url: 'https://example.com/post/1',
        embedType: EmbedType.other,
      );

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: EmbedScope(
              config: EmbedConfig(embedService: service),
              child: Scaffold(
                body: EmbedWidgetLoader(
                  param: param,
                  controller: controller,
                ),
              ),
            ),
          ),
        );

        await tester.pump();
        await tester.pump();
        await tester.pump();

        expect(fakePlatform.lastCreatedController, isNotNull);
        expect(fakePlatform.lastCreatedController?.loadHtmlCount, 1);
      } finally {
        controller.dispose();
      }
    });

    testWidgets('retained terminal error keeps semantics label',
        (tester) async {
      final semanticsHandle = tester.ensureSemantics();
      const config = EmbedConfig(
        strings: EmbedStrings(
          networkErrorSemanticsLabel: 'Network failure for embed',
        ),
      );
      final controller = buildController(
        param: SocialEmbedParam(
          url: 'https://example.com/post/1',
          embedType: EmbedType.other,
        ),
      );

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: EmbedScope(
              config: config,
              child: Scaffold(
                body: EmbedWidgetLoader(
                  param: SocialEmbedParam(
                    url: 'https://example.com/post/1',
                    embedType: EmbedType.other,
                  ),
                  controller: controller,
                ),
              ),
            ),
          ),
        );

        controller.setLoadingState(
          EmbedLoadingState.error,
          error: const EmbedNetworkException(),
        );
        controller.setDidRetry();
        await tester.pump();

        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.label == 'Network failure for embed',
          ),
          findsOneWidget,
        );
      } finally {
        controller.dispose();
        semanticsHandle.dispose();
      }
    });
  });
}
