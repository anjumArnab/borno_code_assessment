import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/sync/sync_controller.dart';

class SyncStatusBanner extends StatelessWidget {
  const SyncStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<SyncController>(
      builder: (context, sync, _) {
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final pending = sync.pendingCount;

        if (!sync.isOnline) {
          final message = pending > 0
              ? "You're offline — $pending change${pending == 1 ? '' : 's'} saved on this device and will sync automatically."
              : "You're offline — your saved courses and notes still work.";
          return _Banner(
            icon: Icons.cloud_off_rounded,
            backgroundColor: scheme.tertiaryContainer,
            foregroundColor: scheme.onTertiaryContainer,
            message: message,
          );
        }

        if (sync.isSyncing) {
          return _Banner(
            leading: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: scheme.onSecondaryContainer),
            ),
            backgroundColor: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
            message: 'Syncing your changes…',
          );
        }

        if (sync.lastError != null) {
          return _Banner(
            icon: Icons.sync_problem_rounded,
            backgroundColor: scheme.errorContainer,
            foregroundColor: scheme.onErrorContainer,
            message: sync.lastError!,
            actionLabel: 'Retry',
            onAction: sync.syncNow,
          );
        }

        if (pending > 0) {
          return _Banner(
            icon: Icons.cloud_upload_outlined,
            backgroundColor: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
            message: '$pending change${pending == 1 ? '' : 's'} waiting to sync',
            actionLabel: 'Sync',
            onAction: sync.syncNow,
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    this.icon,
    this.leading,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData? icon;
  final Widget? leading;
  final Color backgroundColor;
  final Color foregroundColor;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          child: Row(
            children: [
              leading ?? Icon(icon, size: 18, color: foregroundColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: foregroundColor,
                    height: 1.25,
                  ),
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: foregroundColor,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(actionLabel!, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
