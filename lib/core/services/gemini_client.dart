import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// An error from the Gemini API, with a message that can be shown to users.
class GeminiException implements Exception {
  GeminiException(this.message);
  final String message;

  @override
  String toString() => 'GeminiException: $message';
}

/// Sends prompts to the Gemini API and returns the JSON text it answers with.
///
/// Shared by every feature that talks to Gemini (receipt scan, recipes).
/// When a model is busy or retired, the next model in the list is tried.
class GeminiClient {
  /// [apiKey] is a fixed key (used by tests). [keyProvider] returns the
  /// current key each time, so a key typed into the app is picked up.
  GeminiClient({String? apiKey, this._keyProvider, http.Client? client})
    : _fixedKey = apiKey,
      _client = client ?? http.Client();

  // 실행 시: flutter run -d chrome --dart-define-from-file=env.json
  // (키를 소스코드에 직접 넣거나 커밋하지 마세요)
  final String? _fixedKey;
  final String Function()? _keyProvider;
  final http.Client _client;

  String get _apiKey =>
      _fixedKey ??
      _keyProvider?.call() ??
      const String.fromEnvironment('GEMINI_API_KEY');

  /// Whether an API key was provided at launch.
  bool get hasApiKey => _apiKey.isNotEmpty;

  // 실행 시 모델을 바꾸려면: --dart-define=GEMINI_MODEL=모델이름
  static const _modelFromEnv = String.fromEnvironment('GEMINI_MODEL');

  /// 위에서부터 차례로 시도한다. 바쁘거나(503) 없는(404) 모델이면
  /// 다음 모델로 넘어간다.
  ///
  /// 2.5 계열은 새 사용자에게 더 이상 제공되지 않아(404) 뺐다.
  static const _fallbackModels = [
    'gemini-3.6-flash',
    'gemini-3.5-flash',
    'gemini-3.8-flash',
    'gemini-3.7-flash',
    'gemini-3.5-flash-lite',
  ];

  /// 모델을 바꿔 가며 시도하는 전체 시간의 한계. 넘으면 더 시도하지 않는다.
  static const _totalTimeLimit = Duration(seconds: 90);

  static Uri _endpointOf(String model) => Uri.parse(
    'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
  );

  /// 이 상태 코드면 다른 모델로 다시 시도해 볼 만하다.
  static bool _canTryNextModel(int statusCode) =>
      const {404, 429, 500, 503}.contains(statusCode);

  /// Asks Gemini to answer with a JSON document and returns its text.
  ///
  /// [userParts] are Gemini `parts` (text or `inlineData` for images).
  /// Throws [GeminiException] when no model could answer.
  Future<String> generateJson({
    required String systemPrompt,
    required List<Map<String, Object>> userParts,
    double temperature = 0,
  }) async {
    if (_apiKey.isEmpty) {
      throw GeminiException(
        'AI 키가 설정되지 않았어요.\n'
        '내 냉장고 화면 위쪽의 키 버튼(🔑)에서 Gemini API 키를 입력해 주세요.',
      );
    }

    final requestBody = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': [
        {'role': 'user', 'parts': userParts},
      ],
      'generationConfig': {
        'temperature': temperature,
        'responseMimeType': 'application/json',
      },
    });

    // 모델을 차례로 시도한다. 바쁘거나 없는 모델이면 다음 모델로 넘어간다.
    final models = [
      if (_modelFromEnv.isNotEmpty) _modelFromEnv,
      ..._fallbackModels,
    ];
    final tried = <String>[];
    http.Response? res;
    // 모델마다 오래 기다리다 전체가 너무 길어지지 않도록 시간 제한을 둔다.
    final stopwatch = Stopwatch()..start();
    for (final model in models) {
      if (tried.isNotEmpty && stopwatch.elapsed > _totalTimeLimit) break;
      tried.add(model);
      try {
        res = await _post(model, requestBody);
      } on TimeoutException {
        res = null;
        continue;
      }
      if (!_canTryNextModel(res.statusCode)) break;
    }

    final response = res;
    if (response == null) {
      throw GeminiException(
        '응답 시간이 초과됐어요. 시도한 모델: ${tried.join(', ')}\n'
        '잠시 후 다시 시도해 주세요.',
      );
    }

    final body = utf8.decode(response.bodyBytes);
    if (response.statusCode != 200) {
      throw GeminiException(_describeError(response.statusCode, body, tried));
    }

    try {
      final text =
          jsonDecode(body)['candidates'][0]['content']['parts'][0]['text']
              as String;
      return _stripCodeFence(text);
    } catch (_) {
      // 안전 필터로 막혔거나 형식이 다른 답변이 오면 여기로 온다.
      throw GeminiException('AI 답변을 읽지 못했어요. 다시 시도해 주세요.');
    }
  }

  /// 모델이 JSON을 ```json ... ``` 코드블록으로 감싸 보내도 읽을 수 있게 한다.
  static String _stripCodeFence(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('```')) return trimmed;
    final firstLineEnd = trimmed.indexOf('\n');
    final withoutOpening = firstLineEnd == -1
        ? trimmed
        : trimmed.substring(firstLineEnd + 1);
    final closing = withoutOpening.lastIndexOf('```');
    return (closing == -1
            ? withoutOpening
            : withoutOpening.substring(0, closing))
        .trim();
  }

  /// Sends [requestBody] to [model], retrying a few times while it is busy.
  ///
  /// Throws [TimeoutException] when every attempt timed out.
  Future<http.Response> _post(String model, String requestBody) async {
    const maxAttempts = 2;
    for (var attempt = 1; ; attempt++) {
      try {
        final res = await _client
            .post(
              _endpointOf(model),
              headers: {
                'Content-Type': 'application/json; charset=utf-8',
                'x-goog-api-key': _apiKey,
              },
              body: requestBody,
            )
            .timeout(const Duration(seconds: 60));
        // 일시적으로 바쁜 서버(503)만 같은 모델로 한 번 더 시도한다.
        if (res.statusCode != 503 || attempt == maxAttempts) return res;
      } on TimeoutException {
        if (attempt == maxAttempts) rethrow;
      } on http.ClientException catch (error) {
        throw GeminiException('네트워크 오류: $error');
      }
      await Future<void>.delayed(Duration(seconds: 2 * attempt));
    }
  }

  /// Turns an error response into a message a user can act on.
  String _describeError(int statusCode, String body, List<String> tried) {
    switch (statusCode) {
      case 403:
        return '이 API 키로는 Gemini를 쓸 수 없어요 (권한 없음).\n'
            '개인 구글 계정의 Google AI Studio에서 새 키를 발급받아 보세요.\n\n$body';
      case 429:
        return 'AI 무료 사용량을 모두 썼어요. 잠시 후(최대 하루) 다시 시도하거나, '
            '다른 API 키를 사용해 주세요.\n시도한 모델: ${tried.join(', ')}';
      case 404 || 500 || 503:
        return '지금 AI 서버가 바쁘거나 쓸 수 없는 모델이에요.\n'
            '시도한 모델: ${tried.join(', ')}\n'
            '잠시 후 다시 시도해 주세요. (오류 $statusCode)';
      default:
        return 'API 오류 ($statusCode): $body';
    }
  }
}
