import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/models/model_spec.dart';
import '../../../../core/providers/settings_provider.dart';
import '../../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../../icons/lucide_adapter.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../../shared/widgets/ios_form_text_field.dart';
import '../../../../shared/widgets/ios_settings_rows.dart';
import '../../../../shared/widgets/ios_tactile.dart';
import '../../../../shared/widgets/sliding_segmented_tabs.dart';
import '../../../../shared/widgets/snackbar.dart';
import 'model_spec_form_controller.dart';
import 'spec_field_header.dart';
import 'model_route_fields.dart';
import 'model_avatar_field.dart';

class BasicSection extends StatelessWidget {
  const BasicSection({
    super.key,
    required this.controller,
    this.desktop = false,
  });

  final bool desktop;

  final ModelSpecFormController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context)!;
        final spec = controller.spec;
        final kind = ProviderConfig.classify(
          controller.config.id,
          explicitType: controller.providerConfig.providerType,
        );
        final types = [
          if (!controller.config.isFal) ...[
            ModelType.chat,
            ModelType.embedding,
          ],
          if (kind != ProviderKind.claude || spec.type.isMedia) ...[
            ModelType.image,
            ModelType.video,
          ],
        ];
        if (!types.contains(spec.type)) types.add(spec.type);
        final media = spec.type.isMedia;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModelAvatarField(controller: controller, desktop: desktop),
            SpecFieldHeader(
              label: l10n.modelDetailSheetModelIdLabel,
              source: controller.isApiModelIdOverridden
                  ? SpecSource.override
                  : SpecSource.fallback,
              overridden: controller.isApiModelIdOverridden && controller.isNew,
              onReset: controller.isNew ? controller.resetApiModelId : null,
            ),
            if (controller.isNew)
              IosFormTextField(
                label: '',
                controller: controller.apiModelIdController,
                hintText: controller.config.isFal
                    ? 'fal-ai/flux/dev'
                    : l10n.modelDetailSheetModelIdHint,
                inlineLabel: false,
                onChanged: controller.setApiModelId,
              )
            else
              _ReadOnlyIdField(controller: controller),
            const SizedBox(height: 8),
            SpecFieldHeader(
              label: l10n.modelDetailSheetModelNameLabel,
              source: controller.isDisplayNameOverridden
                  ? SpecSource.override
                  : SpecSource.fallback,
              overridden: controller.isDisplayNameOverridden,
              onReset: controller.resetDisplayName,
            ),
            IosFormTextField(
              label: '',
              controller: controller.displayNameController,
              inlineLabel: false,
              onChanged: controller.setDisplayName,
            ),
            if (controller.isArkEndpoint)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 0),
                child: Builder(
                  builder: (context) {
                    final recognized =
                        controller.arkEndpointDisplayFamily != null;
                    final color = recognized
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant;
                    return Row(
                      children: [
                        Icon(
                          recognized
                              ? LucideIcons.circleCheck
                              : LucideIcons.info,
                          size: 14,
                          color: color,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            recognized
                                ? l10n.creationArkEndpointRecognized(
                                    controller.displayNameController.text
                                        .trim(),
                                  )
                                : l10n.creationArkEndpointNameHint,
                            style: TextStyle(fontSize: 12, color: color),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            const SizedBox(height: 8),
            // Media models never show the pricing card, so the switch would
            // have nothing to drive.
            if (!media) ...[
              IosSwitchRow(
                key: const ValueKey('model-spec-peak-enabled'),
                icon: Lucide.clock,
                label: l10n.modelSpecFormPeakPricing,
                subtitle: l10n.modelSpecFormPeakPricingHint,
                value: controller.peakEnabled,
                onChanged: controller.setPeakEnabled,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 2,
                ),
              ),
              if (controller.peakEnabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                  child: Column(
                    children: [
                      _OffPeakWindowRow(
                        label: l10n.modelSpecFormOffPeakWindow,
                        startKey: const ValueKey('model-spec-off-peak-start'),
                        startController: controller.offPeakStartController,
                        startHint: formatMinuteOfDay(
                          ModelPricing.defaultOffPeakStart,
                        ),
                        onStartChanged: controller.setOffPeakStart,
                        endKey: const ValueKey('model-spec-off-peak-end'),
                        endController: controller.offPeakEndController,
                        endHint: formatMinuteOfDay(
                          ModelPricing.defaultOffPeakEnd,
                        ),
                        onEndChanged: controller.setOffPeakEnd,
                      ),
                      const SizedBox(height: 2),
                      _OffPeakWindowRow(
                        label: l10n.modelSpecFormOffPeakWindow2,
                        optionalHint: l10n.modelSpecFormOffPeakWindowOptional,
                        startKey: const ValueKey('model-spec-off-peak-start-2'),
                        startController: controller.offPeakStart2Controller,
                        startHint: '',
                        onStartChanged: controller.setOffPeakStart2,
                        endKey: const ValueKey('model-spec-off-peak-end-2'),
                        endController: controller.offPeakEnd2Controller,
                        endHint: '',
                        onEndChanged: controller.setOffPeakEnd2,
                      ),
                    ],
                  ),
                ),
            ],
            SpecFieldHeader(
              label: l10n.modelDetailSheetModelTypeLabel,
              source:
                  media &&
                      controller.hasMediaModelData &&
                      !controller.isOverridden(ModelSpecField.type)
                  ? SpecSource.catalog
                  : controller.sourceOf(ModelSpecField.type),
              overridden: controller.isOverridden(ModelSpecField.type),
              onReset: () => controller.reset(ModelSpecField.type),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: SlidingSegmentedTabs(
                tabs: [
                  for (final type in types)
                    SegmentedTab(
                      label: switch (type) {
                        ModelType.chat => l10n.modelDetailSheetChatType,
                        ModelType.embedding =>
                          l10n.modelDetailSheetEmbeddingType,
                        ModelType.image => l10n.modelSpecFormImageType,
                        ModelType.video => l10n.modelSpecFormVideoMode,
                        ModelType.decision => l10n.modelTypeDecision,
                        ModelType.other =>
                          l10n.providerDetailPageOtherModelsGroupTitle,
                      },
                    ),
                ],
                index: types.indexOf(spec.type),
                onChanged: (index) => controller.setType(types[index]),
              ),
            ),
            ModelRouteFields(controller: controller, desktop: desktop),
            if (media)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Text(
                  spec.type == ModelType.video
                      ? l10n.creationVideoTypeHelp
                      : l10n.creationImageTypeHelp,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One off-peak window: its label plus the two clock fields that bound it.
///
/// A window may be left entirely empty, which reads as "not in use"; the
/// optional hint spells that out for the second window.
class _OffPeakWindowRow extends StatelessWidget {
  const _OffPeakWindowRow({
    required this.label,
    required this.startKey,
    required this.startController,
    required this.startHint,
    required this.onStartChanged,
    required this.endKey,
    required this.endController,
    required this.endHint,
    required this.onEndChanged,
    this.optionalHint,
  });

  final String label;
  final String? optionalHint;
  final Key startKey;
  final TextEditingController startController;
  final String startHint;
  final ValueChanged<String> onStartChanged;
  final Key endKey;
  final TextEditingController endController;
  final String endHint;
  final ValueChanged<String> onEndChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    color: cs.onSurface.withValues(alpha: 0.85),
                  ),
                ),
              ),
              if (optionalHint != null) ...[
                const SizedBox(width: 6),
                Text(
                  optionalHint!,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
        _ClockField(
          key: startKey,
          controller: startController,
          hintText: startHint,
          onChanged: onStartChanged,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            '–',
            style: TextStyle(
              fontSize: 15,
              color: cs.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ),
        _ClockField(
          key: endKey,
          controller: endController,
          hintText: endHint,
          onChanged: onEndChanged,
        ),
      ],
    );
  }
}

/// A narrow `HH:mm` field for the off-peak window's two ends.
class _ClockField extends StatelessWidget {
  const _ClockField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 74,
      child: IosFormTextField(
        label: '',
        controller: controller,
        hintText: hintText,
        inlineLabel: false,
        outerPadding: EdgeInsets.zero,
        textAlign: TextAlign.center,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9:]')),
          LengthLimitingTextInputFormatter(5),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

class _ReadOnlyIdField extends StatelessWidget {
  const _ReadOnlyIdField({required this.controller});

  final ModelSpecFormController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: IosFormTextField(
              label: '',
              controller: controller.apiModelIdController,
              enabled: false,
              inlineLabel: false,
              outerPadding: EdgeInsets.zero,
            ),
          ),
          IosIconButton(
            icon: Lucide.Copy,
            size: 18,
            minSize: 40,
            tooltip: l10n.shareProviderSheetCopyButton,
            semanticLabel: l10n.shareProviderSheetCopyButton,
            color: cs.onSurface.withValues(alpha: 0.8),
            onTap: () {
              final text = controller.apiModelIdController.text.trim();
              if (text.isEmpty) return;
              Clipboard.setData(ClipboardData(text: text));
              showAppSnackBar(
                context,
                message: l10n.shareProviderSheetCopiedMessage,
                type: NotificationType.success,
              );
            },
          ),
        ],
      ),
    );
  }
}
