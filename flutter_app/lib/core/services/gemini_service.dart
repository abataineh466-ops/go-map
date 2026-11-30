import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../constants/gemini_config.dart';

class GeminiService {
  GenerativeModel? _model;

  GenerativeModel _getModel() {
    if (_model != null) return _model!;
    if (GeminiConfig.apiKey.isEmpty) {
      throw Exception('مفتاح GEMINI_API_KEY غير ممرر في البناء.');
    }
    _model = GenerativeModel(
      model: GeminiConfig.model,
      apiKey: GeminiConfig.apiKey,
      systemInstruction: Content.system(
        'أنت المرشد الذكي والملاحي لتطبيق جو ماب (Go Map) حول العالم. '
        'أجب باللغة العربية بأسلوب واضح، عملي، ومختصر.',
      ),
    );
    return _model!;
  }

  Future<String> askWithLocation({
    required String question,
    required LatLng currentCenter,
  }) async {
    final model = _getModel();
    final prompt =
        'إحداثيات الخريطة الحالية: (${currentCenter.latitude.toStringAsFixed(5)}, ${currentCenter.longitude.toStringAsFixed(5)}).\n'
        'سؤال المستخدم: $question';
    final response = await model.generateContent([Content.text(prompt)]);
    return response.text ?? 'لم أتمكن من توليد إجابة حالياً.';
  }

  Future<String> describeHeritageSite({
    required String name,
    required LatLng location,
  }) async {
    final model = _getModel();
    final prompt =
        'قدم نبذة تاريخية وسياحية مركزة في 4 أسطر عن المعلم الأثري "$name" '
        'الواقع عند الإحداثيات (${location.latitude.toStringAsFixed(5)}, ${location.longitude.toStringAsFixed(5)}): '
        'الحضارة أو الحقبة، أهم ما يميزه، وأفضل نصيحة للزائر.';
    final response = await model.generateContent([Content.text(prompt)]);
    return response.text ?? 'معلم أثري وتاريخي مسجل على الخريطة.';
  }
}
