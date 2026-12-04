import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:tgsoft/themeData/colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// WhatsApp delivery status
// Mirrors Gupshup V2 message-event types exactly
// ─────────────────────────────────────────────────────────────────────────────
enum WhatsAppStatus {
  pending,
  submitted,
  enqueued,
  sent,
  delivered,
  read,
  failed,
  deleted,
}

extension WAStatusX on WhatsAppStatus {
  String get label {
    switch (this) {
      case WhatsAppStatus.pending:
        return 'Pending';
      case WhatsAppStatus.submitted:
        return 'Sending…';
      case WhatsAppStatus.enqueued:
        return 'Queued';
      case WhatsAppStatus.sent:
        return 'Sent';
      case WhatsAppStatus.delivered:
        return 'Delivered';
      case WhatsAppStatus.read:
        return 'Read';
      case WhatsAppStatus.failed:
        return 'Failed';
      case WhatsAppStatus.deleted:
        return 'Deleted';
    }
  }

  IconData get icon {
    switch (this) {
      case WhatsAppStatus.pending:
        return Icons.schedule;
      case WhatsAppStatus.submitted:
        return Icons.hourglass_empty;
      case WhatsAppStatus.enqueued:
        return Icons.hourglass_bottom;
      case WhatsAppStatus.sent:
        return Icons.check;
      case WhatsAppStatus.delivered:
        return Icons.done_all;
      case WhatsAppStatus.read:
        return Icons.done_all;
      case WhatsAppStatus.failed:
        return Icons.error_outline;
      case WhatsAppStatus.deleted:
        return Icons.delete_outline;
    }
  }

  Color get color {
    switch (this) {
      case WhatsAppStatus.pending:
        return Colors.grey;
      case WhatsAppStatus.submitted:
        return AppColors.warning;
      case WhatsAppStatus.enqueued:
        return AppColors.warning;
      case WhatsAppStatus.sent:
        return AppColors.brand500;
      case WhatsAppStatus.delivered:
        return AppColors.brand500;
      case WhatsAppStatus.read:
        return AppColors.success;
      case WhatsAppStatus.failed:
        return AppColors.error;
      case WhatsAppStatus.deleted:
        return Colors.grey;
    }
  }

  static WhatsAppStatus fromString(String? s) {
    switch (s) {
      case 'submitted':
      case 'submitted_no_id':
        return WhatsAppStatus.submitted;
      case 'enqueued':
        return WhatsAppStatus.enqueued;
      case 'sent':
        return WhatsAppStatus.sent;
      case 'delivered':
        return WhatsAppStatus.delivered;
      case 'read':
        return WhatsAppStatus.read;
      case 'failed':
        return WhatsAppStatus.failed;
      case 'deleted':
        return WhatsAppStatus.deleted;
      default:
        return WhatsAppStatus.pending;
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stream helper — watch whatsappStatus on an invoice doc in real time.
//
// Usage (drop into any widget):
//
//   StreamBuilder<WhatsAppStatus>(
//     stream: watchInvoiceWhatsAppStatus(invoice.id),
//     builder: (context, snap) =>
//       WhatsAppStatusBadge(status: snap.data ?? WhatsAppStatus.pending),
//   )
// ─────────────────────────────────────────────────────────────────────────────
Stream<WhatsAppStatus> watchInvoiceWhatsAppStatus(String invoiceId) {
  return FirebaseFirestore.instance
      .collection('invoices')
      .doc(invoiceId)
      .snapshots()
      .map((doc) {
        if (!doc.exists) return WhatsAppStatus.pending;
        return WAStatusX.fromString(doc.data()?['whatsappStatus'] as String?);
      });
}

// ─────────────────────────────────────────────────────────────────────────────
// WhatsAppStatusBadge — tiny inline chip, drop anywhere
// ─────────────────────────────────────────────────────────────────────────────
class WhatsAppStatusBadge extends StatelessWidget {
  final WhatsAppStatus status;
  const WhatsAppStatusBadge({super.key, required this.status});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(status.icon, size: 14, color: status.color),
        const SizedBox(width: 4),
        Text(
          status.label,
          style: TextStyle(
            fontSize: 12,
            color: status.color,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// LiveWhatsAppStatus — self-contained StreamBuilder widget.
// Just pass invoiceId and it handles everything.
//
// Drop this into your existing invoice list tile or invoice detail screen:
//   LiveWhatsAppStatus(invoiceId: invoice.id)
// ─────────────────────────────────────────────────────────────────────────────
class LiveWhatsAppStatus extends StatelessWidget {
  final String invoiceId;
  const LiveWhatsAppStatus({super.key, required this.invoiceId});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<WhatsAppStatus>(
      stream: watchInvoiceWhatsAppStatus(invoiceId),
      builder: (context, snapshot) {
        final status = snapshot.data ?? WhatsAppStatus.pending;
        return WhatsAppStatusBadge(status: status);
      },
    );
  }
}
