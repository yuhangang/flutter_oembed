import 'package:material_ui/material_ui.dart';
import 'package:flutter_oembed/flutter_oembed.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Encapsulates the [NavigationDelegate] creation logic, keeping
/// [EmbedController] focused on state management.
class EmbedNavigationHandler {
  static const Set<String> _alwaysAllowedSchemes = {
    'about',
    'blob',
    'data',
    'javascript',
  };
  static const Duration _userNavigationIntentWindow = Duration(
    milliseconds: 1500,
  );

  /// The parameter configuration containing the URL and type of the embed.
  final SocialEmbedParam param;

  /// The optional configuration provided by the user for customization.
  final EmbedConfig? config;

  /// Returns the current resolved provider rule for internal navigation evaluation.
  final EmbedProviderRule? Function() providerRuleGetter;

  /// A function that returns the current time, used for tests to control time.
  final DateTime Function() _now;

  /// Resolved scaffold background color — captured at build time to avoid
  /// using [BuildContext] across async gaps.
  final Color? backgroundColor;

  /// Whether the embed is currently visible on screen.
  bool isVisible = true;

  /// The OEmbed data being displayed, passed to link-click callbacks for analysis.
  EmbedData? oembedData;

  /// The timestamp of the last recorded user interaction within the WebView.
  DateTime? _lastUserInteractionAt;

  /// The most recent user intent to navigate outside the embed.
  _UserNavigationIntent? _lastUserNavigationIntent;

  /// Creates an [EmbedNavigationHandler].
  ///
  /// [param] is required to identify the embed.
  /// [config] provides optional customization for navigation and logging.
  /// [providerRuleGetter] is used for provider-specific internal navigation handling.
  /// [backgroundColor] helps determine the default background color during loading.
  /// [now] is an optional override for [DateTime.now], primarily for testing.
  EmbedNavigationHandler({
    required this.param,
    required this.config,
    required this.providerRuleGetter,
    this.backgroundColor,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Returns the [NavigationDelegate] for the WebView.
  ///
  /// [onPageFinished] is called when the page finishes loading (can be
  /// overridden per embed type). [loadingStateGetter] lets the delegate check
  /// the current loading state without a direct reference to the controller.
  NavigationDelegate buildDelegate({
    required String? baseUrl,
    required List<String> trustedMainFrameUrls,
    required Future<void> Function() onPageFinished,
    required EmbedLoadingState Function() loadingStateGetter,
    void Function(String url)? onPageStarted,
    void Function(WebResourceError error)? onWebResourceError,
  }) {
    final logger = config?.logger ?? const EmbedLogger.disabled();
    return NavigationDelegate(
      onHttpError: (error) {
        logger.warning('WebView HTTP error', data: {
          'url': param.url,
          'errorCode': error.response?.statusCode,
        });
      },
      onPageStarted: (url) {
        logger.debug('WebView page started loading', data: {
          'url': param.url,
          'loadingUrl': url,
        });
        onPageStarted?.call(url);
      },
      onPageFinished: (url) {
        logger.debug('WebView page finished loading', data: {
          'url': param.url,
          'loadingUrl': url,
        });
        onPageFinished();
      },
      onWebResourceError: (error) {
        logger.warning('WebView resource error', data: {
          'url': param.url,
          'errorCode': error.errorCode,
          'description': error.description,
          'errorType': error.errorType?.toString(),
          'isForMainFrame': error.isForMainFrame,
        });
        onWebResourceError?.call(error);
      },
      onNavigationRequest: (request) async {
        logger.debug('WebView navigation request', data: {
          'url': param.url,
          'targetUrl': request.url,
          'isMainFrame': request.isMainFrame,
        });
        // 1. Custom config override (full control)
        if (config?.onNavigationRequest != null) {
          final decision = await config!.onNavigationRequest!(request);
          if (decision != null) return decision;
        }

        final requestUrl = request.url;
        final uri = Uri.tryParse(requestUrl);
        final state = loadingStateGetter();

        // 2. Always allow internal document URLs required by embed bootstrap.
        if (_isAlwaysAllowedNavigation(requestUrl, uri)) {
          logger.debug('Allowing internal document navigation', data: {
            'url': param.url,
            'targetUrl': requestUrl,
          });
          return NavigationDecision.navigate;
        }

        // 3. Sub-frame navigations are internal embed activity.
        if (!request.isMainFrame) {
          logger.debug('Allowing sub-frame navigation', data: {
            'url': param.url,
            'targetUrl': requestUrl,
          });
          return NavigationDecision.navigate;
        }

        // 5. Allow explicitly trusted main-frame startup URLs while loading.
        if (state == EmbedLoadingState.loading) {
          if (trustedMainFrameUrls.any(
            (trustedUrl) => _urlsMatch(requestUrl, trustedUrl),
          )) {
            logger
                .debug('Allowing trusted main-frame startup navigation', data: {
              'url': param.url,
              'targetUrl': requestUrl,
            });
            return NavigationDecision.navigate;
          }

          if (_isProviderOwnedStartupNavigation(
            requestUri: uri,
            baseUrl: baseUrl,
            trustedMainFrameUrls: trustedMainFrameUrls,
          )) {
            logger.debug('Allowing provider-owned startup navigation', data: {
              'url': param.url,
              'targetUrl': requestUrl,
            });
            return NavigationDecision.navigate;
          }
        }

        // 6. Block unexpected main-frame redirects during startup.
        if (state == EmbedLoadingState.loading) {
          logger.warning(
              'Blocked unexpected main-frame navigation while loading',
              data: {
                'url': param.url,
                'targetUrl': requestUrl,
              });
          return NavigationDecision.prevent;
        }

        final recentIntent = _takeRecentUserNavigationIntent();

        // 7. Ignore hidden/background navigations.
        if (!isVisible) {
          logger
              .debug('Preventing navigation while embed is not visible', data: {
            'url': param.url,
            'targetUrl': requestUrl,
          });
          return NavigationDecision.prevent;
        }

        // 8. Block passive post-load redirects. External launches require a
        // recent user tap captured from inside the document.
        if (uri == null || uri.scheme.isEmpty) {
          logger.warning('Blocked malformed navigation request', data: {
            'url': param.url,
            'targetUrl': requestUrl,
          });
          return NavigationDecision.prevent;
        }

        if (recentIntent == null && !_consumeRecentUserInteraction()) {
          // 4. Provider-specific internal navigation
          final provider = providerRuleGetter();
          if (provider?.shouldAllowNavigation?.call(requestUrl) ?? false) {
            logger.debug(
              'Provider allowed internal navigation',
              data: {
                'url': param.url,
                'provider': provider?.providerName,
                'targetUrl': requestUrl,
              },
            );
            return NavigationDecision.navigate;
          } else {
            logger.warning(
              'Blocked external main-frame navigation without recent user intent',
              data: {
                'url': param.url,
                'targetUrl': requestUrl,
              },
            );
            return NavigationDecision.prevent;
          }
        }

        final externalUrl = recentIntent?.url ?? requestUrl;
        final externalUri = Uri.tryParse(externalUrl) ?? uri;

        await _handleExternalNavigation(
          externalUri,
          callbackUrl: _callbackUrlFor(externalUrl),
          logger: logger,
        );

        return NavigationDecision.prevent;
      },
    );
  }

  /// Determines the appropriate callback URL to pass to [config.onLinkTap].
  ///
  /// TikTok requires returning the original embed URL instead of the clicked URL
  /// due to its specific tracking/navigation behavior.
  String _callbackUrlFor(String requestUrl) {
    final provider = providerRuleGetter();
    final capabilities = provider?.resolveCapabilities(
          param.url,
          embedParams: param.embedParams,
          embedType: param.embedType,
        ) ??
        const EmbedProviderCapabilities();
    return capabilities.useOriginalContentUrlForCallback
        ? param.url
        : requestUrl;
  }

  /// Evaluates whether the [requestUrl] uses a core scheme like `data:` or `about:`
  /// that should never be blocked by navigation rules.
  bool _isAlwaysAllowedNavigation(String requestUrl, Uri? uri) {
    if (requestUrl == 'about:blank') {
      return true;
    }

    final scheme = uri?.scheme.toLowerCase();
    return scheme != null && _alwaysAllowedSchemes.contains(scheme);
  }

  /// Captures an explicit intent by the user to navigate to [url].
  ///
  /// This registers both a general user interaction and a specific navigation
  /// intent, which helps differentiate manual link taps from passive redirects.
  void recordUserNavigationIntent(String url) {
    if (url.isEmpty) return;
    _lastUserInteractionAt = _now();
    _lastUserNavigationIntent = _UserNavigationIntent(
      url: url,
      recordedAt: _now(),
    );
  }

  /// Records a general touch or interaction within the WebView.
  ///
  /// Used primarily for heuristics that require proximity between an action
  /// (like a redirect) and human interaction.
  void recordUserInteraction() {
    _lastUserInteractionAt = _now();
  }

  /// Retrieves and consumes the most recently recorded navigation intent,
  /// provided it falls within the allowed time window.
  ///
  /// Returns `null` if no recent, valid intent is found. Once read, the
  /// intent is cleared to prevent reuse.
  _UserNavigationIntent? _takeRecentUserNavigationIntent() {
    final intent = _lastUserNavigationIntent;
    _lastUserNavigationIntent = null;
    if (intent == null) {
      return null;
    }

    if (_now().difference(intent.recordedAt) > _userNavigationIntentWindow) {
      return null;
    }

    return intent;
  }

  /// Consumes the most recent user interaction timestamp and returns `true`
  /// if an interaction occurred within the allowed window.
  ///
  /// The interaction history is cleared to ensure it is consumed exactly once.
  bool _consumeRecentUserInteraction() {
    final interactionAt = _lastUserInteractionAt;
    _lastUserInteractionAt = null;
    if (interactionAt == null) {
      return false;
    }

    return _now().difference(interactionAt) <= _userNavigationIntentWindow;
  }

  /// Returns `true` if there is a recent, valid user interaction recorded.
  ///
  /// Exposed only for testing without side-effecting internal state.
  bool get hasRecentUserInteractionForTesting {
    final interactionAt = _lastUserInteractionAt;
    return interactionAt != null &&
        _now().difference(interactionAt) <= _userNavigationIntentWindow;
  }

  /// Checks if two URLs are identical, ignoring any trailing slash.
  bool _urlsMatch(String first, String second) {
    return _trimTrailingSlash(first) == _trimTrailingSlash(second);
  }

  /// Removes the trailing slash from [url], if present.
  String _trimTrailingSlash(String url) {
    return url.endsWith('/') ? url.substring(0, url.length - 1) : url;
  }

  /// Determines if a startup navigation belongs to the embed provider
  /// (e.g., passing between subdomains or authentication redirects of the
  /// native service).
  bool _isProviderOwnedStartupNavigation({
    required Uri? requestUri,
    required String? baseUrl,
    required List<String> trustedMainFrameUrls,
  }) {
    final requestHost = requestUri?.host.toLowerCase();
    if (requestHost == null || requestHost.isEmpty) {
      return false;
    }

    final trustedHosts = <String>{
      ..._collectHosts(trustedMainFrameUrls),
      ..._collectHosts([param.url]),
      ..._collectHosts([if (baseUrl != null) baseUrl]),
    };

    return trustedHosts.any((host) => _hostMatches(requestHost, host));
  }

  /// Extracts explicitly defined, non-empty hosts from a list of [urls].
  Set<String> _collectHosts(List<String> urls) {
    return urls
        .map(Uri.tryParse)
        .map((uri) => uri?.host.toLowerCase())
        .whereType<String>()
        .where((host) => host.isNotEmpty)
        .toSet();
  }

  /// Checks if [requestHost] is logically related to [trustedHost].
  ///
  /// This accommodates cases where platforms navigate through subdomains or
  /// root domains owned by the same base provider.
  bool _hostMatches(String requestHost, String trustedHost) {
    return requestHost == trustedHost ||
        requestHost.endsWith('.$trustedHost') ||
        trustedHost.endsWith('.$requestHost') ||
        _baseDomain(requestHost) == _baseDomain(trustedHost);
  }

  /// Extracts the base root domain for a given [host].
  ///
  /// Example: `www.tiktok.com` -> `tiktok.com`
  String _baseDomain(String host) {
    final parts = host.split('.');
    if (parts.length < 2) {
      return host;
    }
    return '${parts[parts.length - 2]}.${parts[parts.length - 1]}';
  }

  /// Facilitates navigation out of the embedded WebView, either by calling
  /// an external [config.onLinkTap] callback or launching the URL natively.
  Future<void> _handleExternalNavigation(
    Uri uri, {
    required String callbackUrl,
    required EmbedLogger logger,
  }) async {
    final scheme = uri.scheme.toLowerCase();
    final targetUrl = uri.toString();

    logger.debug('Handling external navigation', data: {
      'url': param.url,
      'targetUrl': targetUrl,
      'scheme': scheme,
    });

    if (config?.onLinkTap != null) {
      config!.onLinkTap!(callbackUrl, oembedData);
      return;
    }

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        logger.warning('External navigation could not be launched', data: {
          'url': param.url,
          'targetUrl': targetUrl,
        });
      }
    } catch (error, stackTrace) {
      logger.warning(
        'External navigation launch failed',
        data: {
          'url': param.url,
          'targetUrl': targetUrl,
        },
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Wrapper containing information about an explicit request to navigate externally.
class _UserNavigationIntent {
  /// The destination URL.
  final String url;

  /// The time the navigation request was recorded.
  final DateTime recordedAt;

  const _UserNavigationIntent({
    required this.url,
    required this.recordedAt,
  });
}
