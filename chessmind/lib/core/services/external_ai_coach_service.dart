import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

enum ExternalAiProvider {
  none,
  gemini,
  openai,
  claude,
  customOpenAiCompatible;

  String get wireName {
    switch (this) {
      case ExternalAiProvider.none:
        return 'none';
      case ExternalAiProvider.gemini:
        return 'gemini';
      case ExternalAiProvider.openai:
        return 'openai';
      case ExternalAiProvider.claude:
        return 'claude';
      case ExternalAiProvider.customOpenAiCompatible:
        return 'custom_openai_compatible';
    }
  }

  static ExternalAiProvider fromWire(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'gemini':
        return ExternalAiProvider.gemini;
      case 'openai':
        return ExternalAiProvider.openai;
      case 'claude':
      case 'anthropic':
        return ExternalAiProvider.claude;
      case 'custom_openai_compatible':
        return ExternalAiProvider.customOpenAiCompatible;
      default:
        return ExternalAiProvider.none;
    }
  }

  String label(bool isArabic) {
    switch (this) {
      case ExternalAiProvider.none:
        return isArabic ? 'غير مفعّل' : 'Disabled';
      case ExternalAiProvider.gemini:
        return 'Google Gemini';
      case ExternalAiProvider.openai:
        return 'OpenAI';
      case ExternalAiProvider.claude:
        return 'Anthropic Claude';
      case ExternalAiProvider.customOpenAiCompatible:
        return isArabic ? 'مخصّص (OpenAI API)' : 'Custom OpenAI-Compatible';
    }
  }

  String get defaultModel {
    switch (this) {
      case ExternalAiProvider.none:
        return '';
      case ExternalAiProvider.gemini:
        return 'gemini-2.5-flash';
      case ExternalAiProvider.openai:
        return 'gpt-4o-mini';
      case ExternalAiProvider.claude:
        return 'claude-haiku-4-5';
      case ExternalAiProvider.customOpenAiCompatible:
        return 'llama-3.3-70b-versatile';
    }
  }
}

class ExternalAiReply {
  const ExternalAiReply({
    required this.success,
    required this.text,
    this.errorMessage,
  });

  final bool success;
  final String text;
  final String? errorMessage;
}

class AiCoachPositionContext {
  const AiCoachPositionContext({
    required this.fen,
    this.fenAfter,
    this.playedSan,
    this.bestMoveSan,
    this.evaluationText,
    this.pvMoves = const [],
    this.refutationMoves = const [],
    this.userColor,
    this.dialect,
    this.playerElo,
    this.boardFacts,
    required this.isArabic,
  });

  final String fen;
  final String? fenAfter;
  final String? playedSan;
  final String? bestMoveSan;
  final String? evaluationText;
  final List<String> pvMoves;
  final List<String> refutationMoves;
  final String? userColor;
  final String? dialect;
  final int? playerElo;
  final String? boardFacts;
  final bool isArabic;
}

/// Optional BYOK (Bring Your Own Key) AI Chess Coach supporting Gemini, OpenAI,
/// Anthropic Claude, and custom OpenAI-compatible endpoints.
class ExternalAiCoachService {
  static const Duration _timeout = Duration(seconds: 18);

  Future<ExternalAiReply> askCoach({
    required ExternalAiProvider provider,
    required String apiKey,
    String? model,
    String? customEndpoint,
    required AiCoachPositionContext context,
    required String question,
  }) async {
    final trimmedKey = apiKey.trim();
    if (provider == ExternalAiProvider.none || trimmedKey.isEmpty) {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: context.isArabic
            ? 'لم يتم إدخال مفتاح API بعد.'
            : 'No AI API key configured.',
      );
    }

    final resolvedModel = (model != null && model.trim().isNotEmpty)
        ? model.trim()
        : provider.defaultModel;

    final isEgyptian = context.isArabic && context.dialect == 'egyptian';
    final systemPrompt = context.isArabic
        ? (isEgyptian
            ? 'أنت مدرب شطرنج دولي هادئ وذكي داخل تطبيق ChessMind. جاوب بالعامية المصرية المهذبة في 2 إلى 4 جمل إنسانية واضحة (مع إبقاء رموز النقلات بالإنجليزية مثل Nf3)، واشرح التهديد أو الفكرة العملية اعتماداً فقط على الـ FEN ومعطيات المحرك بدون ذكر سنتيبون أو نقلات غير قانونية.'
            : 'أنت مدرب شطرنج دولي هادئ وذكي داخل تطبيق ChessMind. اشرح الفكرة العملية أو التهديد الحقيقي بالعربية السلسة في 2 إلى 4 جمل واضحة اعتماداً فقط على الـ FEN ومعطيات المحرك المرفقة، بدون ذكر سنتيبون أو رموز UCI أو اختراع نقلات غير قانونية.')
        : 'You are a calm, practical International Master chess coach inside ChessMind. Explain the concrete threat or plan in 2–4 plain human sentences grounded strictly in the provided FEN and engine data—no centipawn jargon or illegal moves.';

    final promptBuf = StringBuffer()..writeln('FEN: ${context.fen}');
    if (context.fenAfter != null && context.fenAfter!.isNotEmpty) {
      promptBuf.writeln('FEN After Played Move: ${context.fenAfter}');
    }
    if (context.userColor != null && context.userColor!.isNotEmpty) {
      promptBuf.writeln('User plays as: ${context.userColor}');
    }
    if (context.playerElo != null) {
      promptBuf.writeln('Player rating: ~${context.playerElo}');
    }
    if (context.playedSan != null && context.playedSan!.isNotEmpty) {
      promptBuf.writeln('Played Move: ${context.playedSan}');
    }
    if (context.bestMoveSan != null && context.bestMoveSan!.isNotEmpty) {
      promptBuf.writeln('Engine Best Move: ${context.bestMoveSan}');
    }
    if (context.evaluationText != null && context.evaluationText!.isNotEmpty) {
      promptBuf.writeln('Engine Evaluation: ${context.evaluationText}');
    }
    if (context.pvMoves.isNotEmpty) {
      promptBuf.writeln('Engine Continuation: ${context.pvMoves.take(6).join(' ')}');
    }
    if (context.refutationMoves.isNotEmpty) {
      promptBuf.writeln('Refutation Line: ${context.refutationMoves.take(6).join(' ')}');
    }
    if (context.boardFacts != null && context.boardFacts!.isNotEmpty) {
      promptBuf.writeln('Board Facts: ${context.boardFacts}');
    }
    promptBuf.writeln('Question: $question');
    final userPrompt = promptBuf.toString();

    try {
      switch (provider) {
        case ExternalAiProvider.gemini:
          return await _sendGemini(
            trimmedKey,
            resolvedModel,
            systemPrompt,
            userPrompt,
            context.isArabic,
          );
        case ExternalAiProvider.claude:
          return await _sendClaude(
            trimmedKey,
            resolvedModel,
            systemPrompt,
            userPrompt,
            context.isArabic,
          );
        case ExternalAiProvider.openai:
          return await _sendOpenAiCompatible(
            'https://api.openai.com/v1/chat/completions',
            trimmedKey,
            resolvedModel,
            systemPrompt,
            userPrompt,
            context.isArabic,
          );
        case ExternalAiProvider.customOpenAiCompatible:
          final ep = (customEndpoint ?? '').trim();
          final uri = Uri.tryParse(ep);
          final isLocalHttp = uri != null &&
              uri.scheme == 'http' &&
              (uri.host == 'localhost' ||
                  uri.host == '127.0.0.1' ||
                  uri.host == '::1');
          final isValidEndpoint = uri != null &&
              uri.host.isNotEmpty &&
              (uri.scheme == 'https' || isLocalHttp);
          if (!isValidEndpoint) {
            return ExternalAiReply(
              success: false,
              text: '',
              errorMessage: context.isArabic
                  ? 'يرجى إدخال رابط Endpoint صالح يبدأ بـ https://.'
                  : 'Please enter a valid HTTPS endpoint URL.',
            );
          }
          return await _sendOpenAiCompatible(
            ep,
            trimmedKey,
            resolvedModel,
            systemPrompt,
            userPrompt,
            context.isArabic,
          );
        case ExternalAiProvider.none:
          return const ExternalAiReply(
            success: false,
            text: '',
            errorMessage: 'Disabled',
          );
      }
    } on TimeoutException {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: context.isArabic
            ? 'انتهت مهلة الاتصال بمزود الذكاء الاصطناعي.'
            : 'AI provider request timed out.',
      );
    } catch (e) {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: e.toString(),
      );
    }
  }

  Future<ExternalAiReply> _sendGemini(
    String apiKey,
    String model,
    String systemPrompt,
    String userPrompt,
    bool isArabic,
  ) async {
    final uri = Uri.parse(
      'https://generativelanguage.googleapis.com/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
    );
    final payload = {
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': userPrompt},
          ],
        },
      ],
      'generationConfig': {
        'temperature': 0.35,
        'maxOutputTokens': 900,
        'thinkingConfig': {'thinkingBudget': 0},
      },
    };
    final res = await _postJson(uri, payload, {'x-goog-api-key': apiKey});
    if (res.status < 200 || res.status >= 300) {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: 'Gemini HTTP ${res.status}',
      );
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final candidates = decoded['candidates'] as List<dynamic>? ?? const [];
    if (candidates.isNotEmpty) {
      final content = (candidates.first as Map<String, dynamic>)['content']
          as Map<String, dynamic>?;
      final parts = content?['parts'] as List<dynamic>? ?? const [];
      if (parts.isNotEmpty) {
        final text =
            ((parts.first as Map<String, dynamic>)['text'] as String? ?? '')
                .trim();
        if (text.isNotEmpty) {
          return ExternalAiReply(success: true, text: text);
        }
      }
    }
    return ExternalAiReply(
      success: false,
      text: '',
      errorMessage: isArabic ? 'رد فارغ من Gemini.' : 'Empty Gemini reply.',
    );
  }

  Future<ExternalAiReply> _sendOpenAiCompatible(
    String url,
    String apiKey,
    String model,
    String systemPrompt,
    String userPrompt,
    bool isArabic,
  ) async {
    final res = await _postJson(
      Uri.parse(url),
      {
        'model': model,
        'temperature': 0.35,
        'max_tokens': 900,
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': userPrompt},
        ],
      },
      {'Authorization': 'Bearer $apiKey'},
    );
    if (res.status < 200 || res.status >= 300) {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: 'Provider HTTP ${res.status}',
      );
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final choices = decoded['choices'] as List<dynamic>? ?? const [];
    if (choices.isNotEmpty) {
      final msg = (choices.first as Map<String, dynamic>)['message']
          as Map<String, dynamic>?;
      final rawText = (msg?['content'] as String? ?? '');
      final text = rawText
          .replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '')
          .trim();
      if (text.isNotEmpty) {
        return ExternalAiReply(success: true, text: text);
      }
    }
    return ExternalAiReply(
      success: false,
      text: '',
      errorMessage: isArabic ? 'رد فارغ من المزود.' : 'Empty provider reply.',
    );
  }

  Future<ExternalAiReply> _sendClaude(
    String apiKey,
    String model,
    String systemPrompt,
    String userPrompt,
    bool isArabic,
  ) async {
    final res = await _postJson(
      Uri.parse('https://api.anthropic.com/v1/messages'),
      {
        'model': model,
        'max_tokens': 450,
        'system': systemPrompt,
        'messages': [
          {'role': 'user', 'content': userPrompt},
        ],
      },
      {
        'x-api-key': apiKey,
        'anthropic-version': '2023-06-01',
      },
    );
    if (res.status < 200 || res.status >= 300) {
      return ExternalAiReply(
        success: false,
        text: '',
        errorMessage: 'Claude HTTP ${res.status}',
      );
    }
    final decoded = jsonDecode(res.body) as Map<String, dynamic>;
    final blocks = decoded['content'] as List<dynamic>? ?? const [];
    if (blocks.isNotEmpty) {
      final text =
          ((blocks.first as Map<String, dynamic>)['text'] as String? ?? '')
              .trim();
      if (text.isNotEmpty) {
        return ExternalAiReply(success: true, text: text);
      }
    }
    return ExternalAiReply(
      success: false,
      text: '',
      errorMessage: isArabic ? 'رد فارغ من Claude.' : 'Empty Claude reply.',
    );
  }

  Future<({int status, String body})> _postJson(
    Uri uri,
    Map<String, dynamic> payload,
    Map<String, String> extraHeaders,
  ) async {
    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      ...extraHeaders,
    };
    final resp = await http
        .post(uri, headers: headers, body: jsonEncode(payload))
        .timeout(_timeout);
    return (status: resp.statusCode, body: resp.body);
  }
}

final externalAiCoachProvider = Provider<ExternalAiCoachService>(
  (ref) => ExternalAiCoachService(),
);
