import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_oembed/src/models/params/x_embed_params.dart';
import 'package:flutter_oembed/src/services/api/base_embed_api.dart';
import 'package:flutter_oembed/src/utils/embed_errors.dart';
import 'package:flutter_oembed/src/models/configs/embed_config.dart';

/// OEmbed API client for X (formerly Twitter).
class XEmbedApi extends BaseEmbedApi {
  const XEmbedApi({this.xParams});

  final XEmbedParams? xParams;

  static const _localeMap = {'en': 'en', 'ms': 'msa', 'zh': 'zh-cn'};

  @override
  String get baseUrl => 'https://publish.twitter.com/oembed';

  @override
  Uri constructUrl(
    String url, {
    String locale = 'en',
    Brightness brightness = Brightness.light,
    Map<String, String>? queryParameters,
    EmbedConfig? config,
  }) {
    final params = {
      'url': url,
      'theme': brightness == Brightness.light ? 'light' : 'dark',
      'lang': _localeMap[locale] ?? 'en',
      'chrome': 'noscrollbar nofooter noborders transparent',
    };

    if (xParams != null) {
      params.addAll(xParams!.toMap());
    }

    if (queryParameters != null) {
      params.addAll(queryParameters);
    }

    final proxyUrl = config?.proxyUrl;
    final resolvedBaseUrl = proxyUrl != null ? '$proxyUrl/$baseUrl' : baseUrl;

    return Uri.parse(resolvedBaseUrl).replace(
      queryParameters: params,
    );
  }

  @override
  Exception handleErrorResponse(http.Response response) {
    if (response.statusCode == 404) return const EmbedDataNotFoundException();
    if (response.statusCode == 403) {
      return const EmbedDataRestrictedAccessException();
    }
    return const EmbedApisException();
  }
}
