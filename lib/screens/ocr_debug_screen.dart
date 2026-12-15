import 'dart:io';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import '../services/bill_amount_parser.dart';
import '../services/date_parser.dart';
import 'confirmation_screen.dart';

class OcrDebugScreen extends StatefulWidget {
  final String imagePath;

  const OcrDebugScreen({super.key, required this.imagePath});

  @override
  State<OcrDebugScreen> createState() => _OcrDebugScreenState();
}

class _OcrDebugScreenState extends State<OcrDebugScreen> {
  String _rawText = '';
  bool _processing = true;
  BillAmountSuggestion? _amountSuggestion;

  @override
  void initState() {
    super.initState();
    _runOcr();
  }

  Future<void> _runOcr() async {
    final recognizer = TextRecognizer(
      script: TextRecognitionScript.latin,
    );

    try {
      final input = InputImage.fromFilePath(widget.imagePath);
      final recognizedText = await recognizer.processImage(input);

      // Date parsing still receives the complete OCR text.
      final candidates = DateParser().parse(recognizedText.text);

      // Amount parsing receives individual OCR lines and their positions.
      final amountSuggestion = BillAmountParser().parse(recognizedText);
      _amountSuggestion = amountSuggestion;

      if (!mounted) return;

      if (candidates.isNotEmpty) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => ConfirmationScreen(
              imagePath: widget.imagePath,
              candidates: candidates,
              amountSuggestion: amountSuggestion,
            ),
          ),
        );
        return;
      }

      setState(() {
        _rawText = recognizedText.text;
        _processing = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _rawText = 'OCR failed: $e';
          _processing = false;
        });
      }
    } finally {
      await recognizer.close();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_processing) {
      return Scaffold(
        appBar: AppBar(title: const Text('Reading document…')),
        body: Column(
          children: [
            _documentPreview(),
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Reading text, dates and bill amounts…'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('No Dates Found')),
      body: Column(
        children: [
          _documentPreview(),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'I couldn\'t find a date in this image.',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'You can still keep the original document and enter its date manually.',
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                            builder: (_) => ConfirmationScreen(
                              imagePath: widget.imagePath,
                              candidates: const [],
                              amountSuggestion: _amountSuggestion,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.edit_calendar),
                      label: const Text('Enter date manually'),
                    ),
                  ),
                  const Divider(height: 32),
                  const Text('Here is what the OCR actually read:'),
                  SelectableText(
                    _rawText.isEmpty ? '(no text detected)' : _rawText,
                    style: const TextStyle(fontSize: 14, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _documentPreview() {
    return Container(
      height: 220,
      width: double.infinity,
      color: Colors.black,
      child: Image.file(
        File(widget.imagePath),
        fit: BoxFit.contain,
      ),
    );
  }
}
