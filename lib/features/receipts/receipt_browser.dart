/// Abre a nota fiscal (NFC-e) no navegador do próprio app, no celular.
///
/// O site da Sefaz de SP recusa a página quando o pedido não vem de um
/// navegador de verdade: responde "Request Rejected" (ou corta a conexão), e
/// a nota não era lida no app. No Chrome do celular a mesma nota abre com os
/// itens. Aqui a página abre num navegador dentro do app, como no Chrome, e
/// o Spendle lê os itens dela assim que aparecem. Se o site pedir alguma
/// confirmação, a pessoa vê a página e responde ali mesmo.
library;

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/i18n.dart';
import 'nfce.dart';

/// Abre [uri] e devolve o HTML da página quando os itens da nota aparecem.
/// null = a pessoa fechou antes.
Future<String?> openReceiptInBrowser(BuildContext context, Uri uri) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ReceiptBrowserPage(uri: uri),
      ),
    );

/// Quanto tempo sem os itens até mostrar a dica de responder o site.
const receiptBrowserHintDelay = Duration(seconds: 12);

/// O HTML do navegador vem como texto JSON (entre aspas, com escapes) no
/// Android e como texto puro no iOS.
String browserText(Object? result) {
  if (result is! String) return '';
  if (result.length >= 2 && result.startsWith('"') && result.endsWith('"')) {
    try {
      final decoded = jsonDecode(result);
      if (decoded is String) return decoded;
    } on FormatException {
      return result;
    }
  }
  return result;
}

class ReceiptBrowserPage extends StatefulWidget {
  const ReceiptBrowserPage({super.key, required this.uri});

  final Uri uri;

  @override
  State<ReceiptBrowserPage> createState() => _ReceiptBrowserPageState();
}

class _ReceiptBrowserPageState extends State<ReceiptBrowserPage> {
  late final WebViewController _web;
  Timer? _poll;
  Timer? _hint;
  bool _showHint = false;
  bool _done = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _check(),
          // Só páginas da Sefaz (.gov.br): nada de seguir para outro site.
          onNavigationRequest: (r) {
            // Quadros dentro da página (ex.: a confirmação "não sou robô")
            // seguem; o que muda a página inteira tem de ser da Sefaz.
            if (!r.isMainFrame) return NavigationDecision.navigate;
            final u = Uri.tryParse(r.url);
            final ok =
                u != null &&
                (u.isScheme('https') || u.isScheme('http')) &&
                u.host.endsWith('.gov.br');
            return ok
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      )
      ..loadRequest(widget.uri);
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _check());
    _hint = Timer(receiptBrowserHintDelay, () {
      if (mounted && !_done) setState(() => _showHint = true);
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _hint?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_done || _checking || !mounted) return;
    _checking = true;
    try {
      final html = browserText(
        await _web.runJavaScriptReturningResult(
          'document.documentElement.outerHTML',
        ),
      );
      if (!mounted || _done) return;
      if (receiptPageHasItems(html) || receiptPageRejected(html)) {
        _done = true;
        Navigator.of(context).pop(html);
      }
    } catch (_) {
      // Página ainda carregando: tenta de novo no próximo segundo.
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Lendo a nota no site da Sefaz')),
      leading: IconButton(
        tooltip: tr('Fechar'),
        icon: const Icon(Icons.close),
        onPressed: () {
          if (_done) return;
          _done = true;
          Navigator.of(context).pop();
        },
      ),
    ),
    body: Column(
      children: [
        if (_showHint)
          Material(
            color: Theme.of(context).colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                tr(
                  'Se o site pedir alguma confirmação, responda aqui mesmo. Os itens entram sozinhos quando a nota aparecer.',
                ),
              ),
            ),
          ),
        Expanded(child: WebViewWidget(controller: _web)),
      ],
    ),
  );
}
