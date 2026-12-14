import 'package:flutter/material.dart';
import 'package:Kelivo/theme/app_font_weights.dart';

import '../../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../../icons/lucide_adapter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/ios_settings_rows.dart';
import '../../../../shared/widgets/ios_tactile.dart';
import '../../../../shared/widgets/ios_form_text_field.dart';
import '../../../../shared/widgets/sliding_segmented_tabs.dart';
import 'model_spec_form_controller.dart';
import 'spec_field_header.dart';

const double kModelSpecValueFieldWidth = 120;

class LimitsPricingSection extends StatelessWidget {
  const LimitsPricingSection({super.key, required this.controller});

  final ModelSpecFormController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context)!;
        final cs = Theme.of(context).colorScheme;
        final peak = controller.peakEnabled;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SpecFieldHeader(
              label: l10n.modelSpecFormLimitsSection,
              source: _limitsSource(),
              overridden:
                  controller.isOverridden(ModelSpecField.contextWindow) ||
                  controller.isOverridden(ModelSpecField.maxOutput),
              onReset: _resetLimits,
            ),
            IosFormTextField(
              key: const ValueKey('model-spec-context-window'),
              label: l10n.modelSpecFormContextWindow,
              controller: controller.contextWindowController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              fieldWidth: kModelSpecValueFieldWidth,
              onChanged: (raw) {
                final trimmed = raw.trim();
                if (trimmed.isEmpty) {
                  controller.setContextWindow(null);
                  return;
                }
                final value = int.tryParse(trimmed);
                if (value != null) controller.setContextWindow(value);
              },
            ),
            IosFormTextField(
              key: const ValueKey('model-spec-max-output'),
              label: l10n.modelSpecFormMaxOutput,
              controller: controller.maxOutputController,
              keyboardType: TextInputType.number,
              textAlign: TextAlign.right,
              fieldWidth: kModelSpecValueFieldWidth,
              onChanged: (raw) {
                final trimmed = raw.trim();
                if (trimmed.isEmpty) {
                  controller.setMaxOutput(null);
                  return;
                }
                final value = int.tryParse(trimmed);
                if (value != null) controller.setMaxOutput(value);
              },
            ),
            const SizedBox(height: 8),
            SpecFieldHeader(
              label: l10n.modelSpecFormPricingSection,
              source: controller.sourceOf(ModelSpecField.pricing),
              overridden: controller.isOverridden(ModelSpecField.pricing),
              onReset: () => controller.reset(ModelSpecField.pricing),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: SlidingSegmentedTabs(
                fitLabels: true,
                tabs: [
                  SegmentedTab(label: l10n.mediaPricingTokens),
                  SegmentedTab(label: l10n.mediaPricingRequest),
                ],
                index: controller.pricePerRequest ? 1 : 0,
                onChanged: (index) => controller.setPricePerRequest(index == 1),
              ),
            ),
            if (controller.pricePerRequest)
              _priceField(
                'model-spec-pricing-request',
                l10n.mediaPricingRate,
                controller.perRequestController,
              )
            else if (peak) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Text(
                  l10n.modelSpecFormPeakPricing,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: AppFontWeights.medium,
                    color: cs.primary,
                  ),
                ),
              ),
              _DualPriceRow(
                label: l10n.modelSpecFormPricingInput,
                peakController: controller.pricingInputPeakController,
                offPeakController: controller.pricingInputController,
                onPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingInputPeak),
                onOffPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingInput),
              ),
              _DualPriceRow(
                label: l10n.modelSpecFormPricingOutput,
                peakController: controller.pricingOutputPeakController,
                offPeakController: controller.pricingOutputController,
                onPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingOutputPeak),
                onOffPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingOutput),
              ),
              _DualPriceRow(
                label: l10n.modelSpecFormPricingCacheRead,
                peakController: controller.pricingCacheReadPeakController,
                offPeakController: controller.pricingCacheReadController,
                onPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheReadPeak),
                onOffPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheRead),
              ),
              _DualPriceRow(
                label: l10n.modelSpecFormPricingCacheWrite,
                peakController: controller.pricingCacheWritePeakController,
                offPeakController: controller.pricingCacheWriteController,
                onPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheWritePeak),
                onOffPeakChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheWrite),
              ),
            ] else ...[
              IosFormTextField(
                key: const ValueKey('model-spec-pricing-input'),
                label: l10n.modelSpecFormPricingInput,
                controller: controller.pricingInputController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.right,
                fieldWidth: kModelSpecValueFieldWidth,
                onChanged: (raw) => _setDouble(raw, controller.setPricingInput),
              ),
              IosFormTextField(
                key: const ValueKey('model-spec-pricing-output'),
                label: l10n.modelSpecFormPricingOutput,
                controller: controller.pricingOutputController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.right,
                fieldWidth: kModelSpecValueFieldWidth,
                onChanged: (raw) =>
                    _setDouble(raw, controller.setPricingOutput),
              ),
              IosFormTextField(
                key: const ValueKey('model-spec-pricing-cache-read'),
                label: l10n.modelSpecFormPricingCacheRead,
                controller: controller.pricingCacheReadController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.right,
                fieldWidth: kModelSpecValueFieldWidth,
                onChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheRead),
              ),
              IosFormTextField(
                key: const ValueKey('model-spec-pricing-cache-write'),
                label: l10n.modelSpecFormPricingCacheWrite,
                controller: controller.pricingCacheWriteController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textAlign: TextAlign.right,
                fieldWidth: kModelSpecValueFieldWidth,
                onChanged: (raw) =>
                    _setDouble(raw, controller.setPricingCacheWrite),
              ),
            ],
            IosFormTextField(
              key: const ValueKey('model-spec-currency'),
              label: l10n.modelSpecFormCurrency,
              controller: controller.currencyController,
              hintText: 'USD',
              textAlign: TextAlign.right,
              fieldWidth: kModelSpecValueFieldWidth,
              onChanged: controller.setCurrency,
            ),
            if (controller.pricePerRequest)
              IosSectionFooter(text: l10n.modelSpecFormPerRequestHint)
            else
              ..._tierFields(context, l10n),
          ],
        );
      },
    );
  }

  List<Widget> _tierFields(BuildContext context, AppLocalizations l10n) => [
    for (final (i, fields) in controller.priceTiers.indexed)
      Column(
        key: ObjectKey(fields),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const IosRowDivider(indent: 12),
          Row(
            children: [
              Expanded(
                child: IosSectionHeader(
                  text: l10n.tokenUsagePriceTier,
                  first: true,
                ),
              ),
              IosIconButton(
                key: ValueKey('model-spec-tier-$i-remove'),
                icon: Lucide.Trash2,
                size: 16,
                minSize: 40,
                color: Theme.of(context).colorScheme.error,
                tooltip: l10n.modelSpecFormRemovePriceTier,
                semanticLabel: l10n.modelSpecFormRemovePriceTier,
                onTap: () => controller.removePriceTier(fields),
              ),
            ],
          ),
          IosFormTextField(
            key: ValueKey('model-spec-tier-$i-threshold'),
            label: l10n.modelSpecFormTierThreshold,
            controller: fields.threshold,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            fieldWidth: kModelSpecValueFieldWidth,
            onChanged: (_) => controller.pricingChanged(),
          ),
          ..._priceFields(l10n, fields, 'model-spec-tier-$i'),
        ],
      ),
    if (controller.priceTiers.isNotEmpty)
      IosSectionFooter(text: l10n.modelSpecFormTierHint),
    IosNavRow(
      key: const ValueKey('model-spec-add-price-tier'),
      label: l10n.modelSpecFormAddPriceTier,
      labelMaxLines: null,
      trailing: Icon(
        Lucide.Plus,
        size: 18,
        color: Theme.of(context).colorScheme.primary,
      ),
      focusable: true,
      onTap: controller.addPriceTier,
    ),
  ];

  SpecSource _limitsSource() {
    if (controller.isOverridden(ModelSpecField.contextWindow) ||
        controller.isOverridden(ModelSpecField.maxOutput)) {
      return SpecSource.override;
    }
    final contextSource = controller.sourceOf(ModelSpecField.contextWindow);
    if (contextSource != SpecSource.fallback) return contextSource;
    return controller.sourceOf(ModelSpecField.maxOutput);
  }

  void _resetLimits() {
    controller.reset(ModelSpecField.contextWindow);
    controller.reset(ModelSpecField.maxOutput);
  }

  void _setDouble(String raw, void Function(double? value) set) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      set(null);
      return;
    }
    final value = double.tryParse(trimmed);
    if (value != null) set(value);
  }

  List<Widget> _priceFields(
    AppLocalizations l10n,
    TokenPriceFields fields,
    String prefix,
  ) => [
    for (final (name, label, field) in [
      ('input', l10n.modelSpecFormPricingInput, fields.input),
      ('output', l10n.modelSpecFormPricingOutput, fields.output),
      ('cache-read', l10n.modelSpecFormPricingCacheRead, fields.cacheRead),
      ('cache-write', l10n.modelSpecFormPricingCacheWrite, fields.cacheWrite),
    ])
      _priceField('$prefix-$name', label, field),
  ];

  Widget _priceField(String key, String label, TextEditingController field) =>
      IosFormTextField(
        key: ValueKey(key),
        label: label,
        controller: field,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        fieldWidth: kModelSpecValueFieldWidth,
        onChanged: (_) => controller.pricingChanged(),
      );
}

/// Peak and off-peak prices on one line, peak first, each field labelled by its
/// placeholder so the row keeps the single-label layout of the plain fields.
class _DualPriceRow extends StatelessWidget {
  const _DualPriceRow({
    required this.label,
    required this.peakController,
    required this.offPeakController,
    required this.onPeakChanged,
    required this.onOffPeakChanged,
  });

  final String label;
  final TextEditingController peakController;
  final TextEditingController offPeakController;
  final ValueChanged<String> onPeakChanged;
  final ValueChanged<String> onOffPeakChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 15,
                fontWeight: AppFontWeights.medium,
                color: cs.onSurface.withValues(alpha: 0.85),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          _field(
            controller: peakController,
            hintText: l10n.modelSpecFormPeakPrice,
            onChanged: onPeakChanged,
          ),
          const SizedBox(width: 8),
          _field(
            controller: offPeakController,
            hintText: l10n.modelSpecFormOffPeakPrice,
            onChanged: onOffPeakChanged,
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hintText,
    required ValueChanged<String> onChanged,
  }) {
    return SizedBox(
      width: 68,
      child: IosFormTextField(
        label: '',
        controller: controller,
        hintText: hintText,
        inlineLabel: false,
        outerPadding: EdgeInsets.zero,
        textAlign: TextAlign.center,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: onChanged,
      ),
    );
  }
}
