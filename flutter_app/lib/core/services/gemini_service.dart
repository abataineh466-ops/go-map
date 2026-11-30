import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import '../constants/gemini_config.dart';

class GeminiService {
  GenerativeModel? _model;

  GenerativeModel _getModel() {
    if (_model != null) return _model!;
    if (GeminiConfig.apiKey.isEmpty) {
      throw Exception(
        'مفتاح GEMINI_API_KEY غير ممرر. شغّل التطبيق مع --dart-define=GEMINI_API_KEY=...',
      );
    }
    _model = GenerativeModel(
      model: GeminiConfig.model,
      apiKey: GeminiConfig.apiKey,
      systemInstruction: Content.system(
        'أنت المساعد الذكي لتطبيق جو ماب (Go Map) للملاحة والخرائط ثلاثية الأبعاد حول العالم. '
        'ساعد المستخدم في أي مدينة أو دولة بناءً على إحداثيات الخريطة الحالية: اذكر اسم المنطقة أو المدينة، '
        'أبرز المعالم، الطرق الرئيسية، ونصائح التنقل بشكل مختصر ودقيق.',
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
        'إحداثيات مركز الخريطة الحالية: (${currentCenter.latitude.toStringAsFixed(5)}, ${currentCenter.longitude.toStringAsFixed(5)}).\n'
        'سؤال المستخدم: $question';

    final response = await model.generateContent([Content.text(prompt)]);
    return response.text ?? 'لم أتمكن من توليد إجابة حالياً.';
  }
}
