import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_oembed/src/models/core/embed_data.dart';
import 'package:flutter_oembed/src/models/params/vimeo_embed_params.dart';
import 'package:flutter_oembed/src/services/api/base_embed_api.dart';
import 'package:flutter_oembed/src/utils/embed_errors.dart';
import 'package:flutter_oembed/src/models/configs/embed_config.dart';

/// OEmbed API client for Vimeo.
class VimeoEmbedApi extends BaseEmbedApi {
  const VimeoEmbedApi(this.width, {this.vimeoParams});

  final double width;
  final VimeoEmbedParams? vimeoParams;

  @override
  String get baseUrl => 'https://vimeo.com/api/oembed.json';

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
      'format': 'json',
      'maxwidth': width.toInt().toString(),
    };

    if (vimeoParams != null) {
      params.addAll(vimeoParams!.toMap());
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
  Map<String, String> get headers => {'Referer': 'https://vimeo.com/'};

  @override
  EmbedData oembedResponseModifier(EmbedData response) {
    return response.copyWith(
      html: response.html.replaceAll('src="//', 'src="https://'),
    );
  }

  @override
  Exception handleErrorResponse(http.Response response) {
    if (response.statusCode == 404) return const EmbedDataNotFoundException();
    return const EmbedApisException();
  }
}
