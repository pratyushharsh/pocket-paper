import 'package:flutter/material.dart';

import '../../controller/print_job_controller.dart';
import '../../models/print_elements.dart';
import 'widgets/barcode_element_widget.dart';
import 'widgets/connection_banner_widget.dart';
import 'widgets/datamatrix_element_widget.dart';
import 'widgets/feed_element_widget.dart';
import 'widgets/image_element_widget.dart';
import 'widgets/pdf417_element_widget.dart';
import 'widgets/qr_code_element_widget.dart';
import 'widgets/text_element_widget.dart';

// ─────────────────────────────────────────────────────────────────────────────
// PaperRollView — Scrollable receipt paper roll that renders decoded
// PrintElements. Accepts an explicit [controller] so each printer column
// has its own independent roll without sharing Provider context.
// ─────────────────────────────────────────────────────────────────────────────

class PaperRollView extends StatefulWidget {
  final PrintJobController controller;

  const PaperRollView({super.key, required this.controller});

  @override
  State<PaperRollView> createState() => _PaperRollViewState();
}

class _PaperRollViewState extends State<PaperRollView> {
  final ScrollController _scrollController = ScrollController();
  int _lastElementCount = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Auto-scroll to the bottom when new elements arrive.
  void _autoScroll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final elements = widget.controller.elements;

        // Trigger auto-scroll when new elements arrive
        if (elements.length > _lastElementCount) {
          _lastElementCount = elements.length;
          _autoScroll();
        } else if (elements.isEmpty) {
          _lastElementCount = 0;
        }

        return Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              // Paper shadow effect — "roll" edges
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 20,
                  spreadRadius: -4,
                  offset: const Offset(0, 4),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 40,
                  spreadRadius: -8,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                color: const Color(0xFFFAF8F5), // Off-white paper
                child: elements.isEmpty
                    ? _buildEmptyState(context)
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        itemCount: elements.length,
                        itemBuilder: (context, index) {
                          return _buildElement(elements[index]);
                        },
                      ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 64,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 16),
            Text(
              'Waiting for print data...',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade400,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Send ESC/POS data to the server\nto see it rendered here',
              style: TextStyle(
                fontSize: 13,
                color: Colors.grey.shade400,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// Routes each PrintElement to its specific rendering widget.
  Widget _buildElement(PrintElement element) {
    return switch (element) {
      TextElement e => TextElementWidget(element: e),
      ImageElement e => ImageElementWidget(element: e),
      BarcodeElement e => BarcodeElementWidget(element: e),
      QrCodeElement e => QrCodeElementWidget(element: e),
      Pdf417Element e => Pdf417ElementWidget(element: e),
      DataMatrixElement e => DataMatrixElementWidget(element: e),
      FeedElement e => FeedElementWidget(element: e),
      CutElement e => CutElementWidget(element: e),
      ConnectionBannerElement e => ConnectionBannerWidget(element: e),
      RawBytesElement _ => const SizedBox.shrink(),
    };
  }
}
