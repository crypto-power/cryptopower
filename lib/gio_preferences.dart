import 'package:flutter/material.dart';

import 'backend/wallet_backend.dart';

class DisplayPreferences extends StatefulWidget {
  const DisplayPreferences({super.key, required this.child});
  final Widget child;
  static DisplayPreferencesState? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DisplayScope>()?.state;
  @override
  State<DisplayPreferences> createState() => DisplayPreferencesState();
}

class DisplayPreferencesState extends State<DisplayPreferences> {
  WalletBackend? _backend;
  static const codes = ['en', 'fr', 'es', 'zh'];
  void load(WalletBackend backend, Map prefs) {
    _backend = backend;
    final index = codes.indexOf(prefs['language'] ?? '');
    setState(() {
      if (index >= 0) language = index;
      theme = prefs['dark'] == true ? ThemeMode.dark : ThemeMode.light;
    });
  }

  Future<void> _save(String name, Object value) async {
    try {
      await _backend?.call('setPreference', {
        'name': name,
        if (value is bool) 'enabled': value else 'value': value,
      });
    } on WalletBackendException {
      if (mounted) debugPrint('Display preference could not be saved');
    }
  }

  ThemeMode? theme;
  void setDark(bool enabled) {
    _save("dark", enabled);
    setState(() => theme = enabled ? ThemeMode.dark : ThemeMode.light);
  }

  int language = 0;
  void select(int value) {
    _save("language", codes[value]);
    setState(() => language = value);
  }

  @override
  Widget build(BuildContext context) => _DisplayScope(
    state: this,
    theme: theme,
    language: language,
    child: widget.child,
  );
}

class _DisplayScope extends InheritedWidget {
  const _DisplayScope({
    required this.theme,
    required this.language,
    required this.state,
    required super.child,
  });
  final ThemeMode? theme;
  final int language;
  final DisplayPreferencesState state;
  @override
  bool updateShouldNotify(_DisplayScope oldWidget) =>
      theme != oldWidget.theme || language != oldWidget.language;
}

class LanguageMenu extends StatelessWidget {
  const LanguageMenu({super.key});
  @override
  Widget build(BuildContext context) {
    final prefs = DisplayPreferences.of(context);
    return DropdownButtonHideUnderline(
      child: DropdownButton<int>(
        value: prefs?.language ?? 0,
        isDense: true,
        isExpanded: true,
        items: [
          for (final (i, name) in const [
            'English',
            'Français',
            'Español',
            '中文',
          ].indexed)
            DropdownMenuItem(
              value: i,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(name, style: const TextStyle(fontSize: 15)),
              ),
            ),
        ],
        onChanged: prefs == null
            ? null
            : (v) {
                if (v != null) prefs.select(v);
              },
      ),
    );
  }
}

String translate(BuildContext context, String label) {
  final index = DisplayPreferences.of(context)?.language ?? 0;
  if (index == 0) return label;
  return _labels[label]?[index - 1] ?? label;
}

// French, Spanish and Simplified Chinese, in the order used by LanguageMenu.
const _labels = <String, List<String>>{
  "24h Change": ["24h Change", "24h Change", "24小时变化"],
  "Abandoned": ["Abandonné", "Abandonado", "已放弃"],
  "About": ["Sur", "Acerca de", "关于"],
  "Account": ["Compte", "Cuenta", "账户"],
  "Account List": ["Account List", "Account List", "账户列表"],
  "Account Selection Warning": [
    "Account Selection Warning",
    "Account Selection Warning",
    "账户选择警告",
  ],
  "Account name": ["Nom du compte", "Nombre de la cuenta", "账户名称"],
  "Accounts": ["Accounts", "Accounts", "账户"],
  "Add": ["Add", "Add", "添加"],
  "Add wallet": ["Ajouter un portefeuille", "Agregar billetera", "添加钱包"],
  "Address": ["Adresse", "Dirección", "地址"],
  "Advanced": ["Avancé", "Avanzado", "高级"],
  "All": ["All", "Todas", "全部"],
  "All servers": ["All servers", "All servers", "所有服务器"],
  "Allow spending from unmixed account": [
    "Autoriser les dépenses à partir d'un compte non mixte",
    "Permitir el gasto de una cuenta no mixta",
    "允许从未混合账户中消费",
  ],
  "Allow to customize all settings. Recommended for advanced users.": [
    "Personnaliser les paramètres. Recommandé aux utilisateurs avancés.",
    "Personaliza los ajustes. Recomendado para usuarios avanzados.",
    "允许自定义所有设置。建议高级用户使用。",
  ],
  "Amount": ["Montant", "Monto", "金额"],
  "Application log": ["Application log", "Application log", "应用日志"],
  "Approved": ["A approuvé", "Aprobado", "已批准"],
  "Auto Setup": ["Auto Setup", "Auto Setup", "自动设置"],
  "Auto ticket purchase": [
    "Achat automatique de billets",
    "compra de billetes de auto",
    "自动购票",
  ],
  "Back": ["Back", "Back", "返回"],
  "Back to Wallets": ["Back to Wallets", "Back to Wallets", "返回钱包"],
  "Backup DEX Seed": ["Backup DEX Seed", "Backup DEX Seed", "备份 DEX 种子"],
  "Be sure to store your seed phrase backup in a secure location.": [
    "Be sure to store your seed phrase backup in a secure location.",
    "Be sure to store your seed phrase backup in a secure location.",
    "请确保将您的种子短语备份保存在安全位置。",
  ],
  "Best block": ["Meilleur bloc", "mejor bloque", "最佳区块"],
  "Bond Strength": ["Bond Strength", "Bond Strength", "保证金强度"],
  "Build": ["Construire", "Construir", "构建"],
  "Build date": ["Date de construction", "La fecha de construcción", "构建日期"],
  "Buy": ["Buy", "Buy", "买入"],
  "Can Buy": ["Can Buy", "Can Buy", "可以购买"],
  "Cancel": ["Annuler", "Cancelar", "取消"],
  "Centralized Exchange": [
    "Centralized Exchange",
    "Centralized Exchange",
    "中心化交易所",
  ],
  "Certificate (Optional)": [
    "Certificate (Optional)",
    "Certificate (Optional)",
    "证书（可选）",
  ],
  "Check for Update API": [
    "Check for Update API",
    "Check for Update API",
    "检查更新 API",
  ],
  "Choose a setup type": [
    "Choisissez une configuration",
    "Elige una configuración",
    "选择设置类型",
  ],
  "Clear": ["effacer", "Limpiar", "清除"],
  "Clear all": ["Tout effacer", "Limpiar todo", "清除所有"],
  "Confirm": ["Confirmer", "Confirmar", "确认"],
  "Confirm Password": ["Confirm Password", "Confirm Password", "确认密码"],
  "Confirm spending passphrase": [
    "Confirmer le mot de passe de dépenses",
    "Confirmar contraseña de gastos",
    "Confirm spending passphrase",
  ],
  "Confirm to sign": [
    "Confirmer pour signer",
    "Confirmar para firmar",
    "Confirm to sign",
  ],
  "Connect to specific peer": [
    "Se connecter à un pair spécifique",
    "Conectarse a un nodo específico",
    "Connect to specific peer",
  ],
  "Consensus Changes": [
    "Le consensus change",
    "Cambios de consenso",
    "Consensus Changes",
  ],
  "Continue": ["Continuer", "Continuar", "Continue"],
  "Copy": ["Copie", "Dupdo", "复制"],
  "Create": ["Créer", "Crear", "Create"],
  "Create and setup the needed accounts for you.": [
    "Create and setup the needed accounts for you.",
    "Create and setup the needed accounts for you.",
    "为您创建并设置所需账户。",
  ],
  "Cryptopower": ["Cryptopower", "cryptopower", "Cryptopower"],
  "Currency": ["Currency", "Currency", "货币"],
  "Current Tier": ["Current Tier", "Current Tier", "当前等级"],
  "Danger zone": ["Danger zone", "Zona peligrosa", "Danger zone"],
  "Debug": ["Debug", "Debug", "调试"],
  "Delete": ["Supprimez", "Borrar", "删除"],
  "Direction": ["Direction", "Direction", "方向"],
  "Discussions": ["Discussions", "Discussions", "讨论"],
  "Documentation": ["Documentation", "Documentación", "Documentation"],
  "Done": ["Done", "Done", "完成"],
  "Easily exchange coins within the app.": [
    "Easily exchange coins within the app.",
    "Easily exchange coins within the app.",
    "在应用内轻松兑换代币。",
  ],
  "English": ["Anglais", "Inglés", "English"],
  "Enter an address and message to sign:": [
    "Entrez une adresse et un message à signer:",
    "Introduce una dirección y un mensaje para firmar:",
    "Enter an address and message to sign:",
  ],
  "Enter an address to validate:": [
    "Entrez une adresse à valider:",
    "Ingrese una dirección para validar:",
    "请输入要验证的地址：",
  ],
  "Enter the address, signature, and message to verify:": [
    "Entrez l'adresse, la signature et le message à vérifier:",
    "Ingrese la dirección, firma y mensaje para verificar:",
    "请输入地址、签名和消息以验证：",
  ],
  "Enter wallet name": [
    "Entrez le nom du portefeuille",
    "Ingrese el nombre de la billetera",
    "Enter wallet name",
  ],
  "Epoch": ["Epoch", "Epoch", "时代"],
  "Expired": ["Expiré", "Caducado", "Expired"],
  "Export": ["Export", "Export", "导出"],
  "Export wallet seed": ["Export wallet seed", "Export wallet seed", "导出钱包种子"],
  "Extended public key": [
    "Clé publique étendue",
    "Clave pública extendida",
    "Extended public key",
  ],
  "Failed": ["Failed", "Failed", "失败"],
  "Fee": ["Frais", "Tarifa", "Fee"],
  "Fetch Exchange Rate": [
    "Récupérer le taux de change",
    "Obtener tipo de cambio",
    "汇率",
  ],
  "Fetch proposals": [
    "Récupérer les propositions",
    "Obtener propuestas",
    "Fetch proposals",
  ],
  "Filter": ["Filter", "Filter", "筛选"],
  "For more information, click and please visit the Decred documentation.": [
    "Pour plus d'informations, veuillez consulter la documentation Decred.",
    "Para obtener más información, visite la documentación de Decred",
    "For more information, click and please visit the Decred documentation.",
  ],
  "For wallets that have enabled privacy before.": [
    "For wallets that have enabled privacy before.",
    "For wallets that have enabled privacy before.",
    "对于之前启用隐私的钱包",
  ],
  "From": ["De", "De", "来自"],
  "General": ["Général", "General", "常规"],
  "Generate new address": [
    "Générer une nouvelle adresse",
    "Generar nueva dirección",
    "Generate new address",
  ],
  "Get Started": ["Commencer", "Empezar", "开始使用"],
  "Got it": ["J'ai compris", "Entiendo", "Got it"],
  "Governance": ["Gouvernance", "Gobernancia", "Governance"],
  "Help": ["Aider", "Ayudar", "帮助"],
  "How does Governance Work?": [
    "Comment fonctionne la gouvernance?",
    "¿Cómo funciona la gobernanza?",
    "治理机制如何运作？",
  ],
  "How does StakeShuffle++ mixer enhance your privacy?": [
    "How does StakeShuffle++ mixer enhance your privacy?",
    "How does StakeShuffle++ mixer enhance your privacy?",
    "StakeShuffle++ 混合器如何增强您的隐私？",
  ],
  "Immature": ["Immature", "Inmaduro", "未成熟"],
  "Immediate": ["Immediate", "Immediate", "即时"],
  "Import a watch-only wallet": [
    "Importer un porte-monnaie en observation seule",
    "Importar una cartera de solo mirar",
    "导入仅观察钱包",
  ],
  "In Progress": ["In Progress", "In Progress", "进行中"],
  "Info": ["Info", "Info", "信息"],
  "Integrated Exchange": [
    "Integrated Exchange",
    "Integrated Exchange",
    "集成交易所",
  ],
  "Keep in mind": ["Keep in mind", "Keep in mind", "请记住"],
  "Language": ["Langue", "Idioma", "语言"],
  "Latest block": ["Latest block", "Latest block", "最新区块"],
  "License": ["Licence", "Licencia", "许可证"],
  "Limit": ["Limit", "Limit", "限价"],
  "Live Tickets": ["Billets en direct", "Boletos en vivo", "活动票"],
  "Locked": ["Fermé à clé", "Bloqueado", "已锁定"],
  "Locked In": ["Locked In", "Locked In", "已锁定"],
  "Log Level": ["Log Level", "Log Level", "日志级别"],
  "Login": ["Login", "Login", "登录"],
  "Lots": ["Lots", "Lots", "手数"],
  "Manual Setup": ["Manual Setup", "Manual Setup", "手动设置"],
  "Market": ["Market", "Market", "市场"],
  "Market Overview": ["Market Overview", "Market Overview", "市场概览"],
  "Message": ["Message", "Mensaje", "消息"],
  "Mix": ["Mélanger", "Mezcla", "混合"],
  "Mixed": ["Mezclado", "Mixte", "已混合"],
  "Mixed account": ["Compte mixte", "Cuenta mixta", "混合账户"],
  "Mixer": ["Mixer", "Mezclador", "混合器"],
  "Mixer Setup": ["Mixer Setup", "Mixer Setup", "混合器设置"],
  "Multi-wallet support": [
    "Multi-wallet support",
    "Multi-wallet support",
    "多钱包支持",
  ],
  "Name": ["Name", "Name", "名称"],
  "Network": ["Réseau", "Red", "网络"],
  "Network Privacy": ["Network Privacy", "Network Privacy", "网络隐私"],
  "New Password": ["New Password", "New Password", "新密码"],
  "New Tier": ["New Tier", "New Tier", "新等级"],
  "New wallet": ["Nouveau portefeuille", "Cartera nueva", "新钱包"],
  "Newest": ["Newest", "Recientes", "最新"],
  "Next": ["Suivant", "Siguiente", "下一步"],
  "No": ["Non:", "No:", "否"],
  "No transactions": [
    "Aucune transaction pour le moment.",
    "No hay transacciones.",
    "无交易记录",
  ],
  "Not Synced": ["Not Synced", "No sincronizado", "未同步"],
  "Oldest": ["Oldest", "Antiguas", "最早"],
  "Orders you create will be shown here.": [
    "Orders you create will be shown here.",
    "Orders you create will be shown here.",
    "您创建的订单将显示在此处。",
  ],
  "Overview": ["Vue d'ensemble", "Resumen", "概览"],
  "Pair": ["Pair", "Pair", "对"],
  "Peers connected": ["Les pairs connectés", "Compañeros conectados", "已连接的节点"],
  "Pending": ["En attendant", "Pendiente", "待处理"],
  "Please select a server or add a DEX server you would like to trade in.": [
    "Please select a server or add a DEX server you would like to trade in.",
    "Please select a server or add a DEX server you would like to trade in.",
    "请选择您希望交易的服务器，或添加一个DEX服务器。",
  ],
  "Please set a trading password to start.": [
    "Please set a trading password to start.",
    "Please set a trading password to start.",
    "请设置交易密码以开始。",
  ],
  "Post Bond": ["Post Bond", "Post Bond", "发布保证金"],
  "Price": ["Price", "Price", "价格"],
  "Proposals": ["Les propositions", "Propuestas", "提案"],
  "Published": ["Publié", "Publicado", "已发布"],
  "Receive": ["Recevoir", "Recibir", "接收"],
  "Received": ["Reçu", "Recibidas", "已接收"],
  "Receiving": ["Receiving", "Receiving", "接收中"],
  "Recent Proposals": ["Propositions récentes", "Propuestas Recientes", "最近提案"],
  "Recent Trades": ["Recent Trades", "Recent Trades", "最近交易"],
  "Recent Transactions": [
    "Transactions récentes",
    "Transacciones Recientes",
    "最近交易记录",
  ],
  "Recommended": ["Recommandé", "Recomendado", "推荐"],
  "Regular Transactions": [
    "Regular Transactions",
    "Regular Transactions",
    "常规交易",
  ],
  "Rejected": ["Rejeté", "Rechazado", "已拒绝"],
  "Rename account": [
    "Renommer le compte",
    "Vuelva a nombrar la cuenta",
    "重命名账户",
  ],
  "Rename wallet": ["Change wallet name", "Change wallet name", "重命名钱包"],
  "Rescan blockchain": [
    "Rescanner blockchain",
    "Volver a escanear la blockchain",
    "重新扫描区块链",
  ],
  "Reset DEX data": ["Reset DEX data", "Reset DEX data", "重置DEX数据"],
  "Restoration Seed (optional)": [
    "Restoration Seed (optional)",
    "Restoration Seed (optional)",
    "恢复种子（可选）",
  ],
  "Restore existing wallet": [
    "Restaurer un portefeuille existant",
    "Restaurar una billetera existente",
    "恢复现有钱包",
  ],
  "Restore wallet": [
    "Restaurer le portefeuille",
    "Restaurar billetera",
    "恢复钱包",
  ],
  "Revoked": ["Révoqué", "Revocado", "已撤销"],
  "Save": ["Sauver", "Guardar", "保存"],
  "Search": ["Recherche", "Búsqueda", "搜索"],
  "Security": ["Security", "Seguridad", "安全"],
  "Security tools": ["Outils de sécurité", "Herramientas de seguridad", "安全工具"],
  "Select Asset Type": ["Select Asset Type", "Select Asset Type", "选择资产类型"],
  "Select Server": ["Select Server", "Select Server", "选择服务器"],
  "Select the correct phrases to verify.": [
    "Select the correct phrases to verify.",
    "Select the correct phrases to verify.",
    "选择正确的短语进行验证。",
  ],
  "Selected UTXO": ["Selected UTXO", "Selected UTXO", "已选择 UTXO"],
  "Sell": ["Sell", "Sell", "卖出"],
  "Send": ["Envoyer", "Enviar", "发送"],
  "Send, receive and exchange Decred, Bitcoin and Litecoin.": [
    "Send, receive and exchange Decred, Bitcoin and Litecoin.",
    "Send, receive and exchange Decred, Bitcoin and Litecoin.",
    "发送、接收和交换 Decred、比特币和莱特币。",
  ],
  "Sending": ["Sending", "Sending", "发送中"],
  "Sent": ["Envoyé", "Enviadas", "已发送"],
  "Server": ["Server", "Server", "服务器"],
  "Server URL": ["Server URL", "Server URL", "服务器URL"],
  "Set Password": ["Set Password", "Set Password", "设置密码"],
  "Set up": ["Set up", "Set up", "设置"],
  "Set up mixer for this wallet": [
    "Set up mixer for this wallet",
    "Set up mixer for this wallet",
    "为此钱包设置混合器",
  ],
  "Settings": ["Paramètres", "Configuración", "设置"],
  "Settled": ["Settled", "Settled", "已结算"],
  "Sign message": ["Signer le message", "Firmar mensaje", "签署消息"],
  "Signature": ["Signature", "Firma", "签名"],
  "Skip": ["Skip", "Skip", "跳过"],
  "Source": ["Source", "Source", "来源"],
  "Spendable": ["Disponible", "Disponible", "可用"],
  "Spending passphrase": [
    "Mot de passe de dépenses",
    "Pasar contraseña",
    "支出密码",
  ],
  "Staking": ["Jalonnement", "replanteo", "质押中"],
  "Staking Activities": ["Staking Activities", "Staking Activities", "质押活动"],
  "Staking Info": ["Staking Info", "Staking Info", "质押信息"],
  "Staking Transactions": [
    "Staking Transactions",
    "Staking Transactions",
    "质押交易",
  ],
  "Start": ["Start", "Start", "开始"],
  "Startup Password": [
    "Mot de passe de démarrage",
    "Contraseña de inicio",
    "启动密码",
  ],
  "Statistics": ["Statistiques", "Estadísticas", "统计"],
  "Status": ["Statut", "Estado", "状态"],
  "Step 1/2": ["Step 1/2", "Step 1/2", "步骤 1/2"],
  "Step 2/2": ["Step 2/2", "Step 2/2", "步骤 2/2"],
  "Summary": ["Summary", "Summary", "概述"],
  "Sync": ["Synchronisation", "Sincronización", "同步"],
  "Synced": ["Synchronisé", "Sincronizado", "已同步"],
  "Syncing progress": [
    "Synchronisation en cours",
    "Progreso de la sincronización",
    "同步进度",
  ],
  "The seed phrase is EXTREMELY IMPORTANT.": [
    "The seed phrase is EXTREMELY IMPORTANT.",
    "The seed phrase is EXTREMELY IMPORTANT.",
    "助记词非常重要。",
  ],
  "Ticket Price": ["Prix du ticket", "Precio del billete", "票价"],
  "Tickets": ["Tickets", "Tickets", "票"],
  "To": ["À", "Enviar a", "到"],
  "Token": ["Token", "Token", "代币"],
  "Total": ["Total", "Total", "总计"],
  "Total Reward": ["Total Reward", "Total Reward", "总奖励"],
  "Total votes": ["Total votes", "Total votes", "总票数"],
  "Trade": ["Trade", "Trade", "交易"],
  "Trade History": ["Trade History", "Trade History", "交易历史"],
  "Transaction ID": ["Transaction ID", "ID de la transacción", "交易ID"],
  "Transaction details": ["Transaction Details", "Transaction Details", "交易详情"],
  "Transactions": ["Transactions", "Transacciones", "交易"],
  "Transferred": ["Transféré", "Transferida", "已转账"],
  "Treasury Spending": ["Treasury Spending", "Treasury Spending", "财库支出"],
  "Type": ["Type", "Type", "类型"],
  "Under Review": ["À l'étude", "Bajo revisión", "审核中"],
  "Unmined": ["Non miné", "sin minar", "未开采"],
  "Unmixed": ["sans mélange", "sin mezclar", "未混合"],
  "Unmixed account": ["Unmixed account", "Unmixed account", "未混合账户"],
  "Upcoming": ["Upcoming", "Upcoming", "即将到来"],
  "Use the most common settings. Recommended for most users.": [
    "Utiliser les paramètres courants, recommandés pour la plupart des utilisateurs.",
    "Usa los ajustes habituales, recomendados para la mayoría de los usuarios.",
    "使用最常见的设置。推荐给大多数用户。",
  ],
  "Valid signature": ["Signature valide", "Firma válida", "有效签名"],
  "Validate": ["Valider", "Validar", "验证"],
  "Validate address": ["Valider l'adresse", "Validar dirección", "验证地址"],
  "Verify": ["Verify", "Verify", "验证"],
  "Verify Seed Phrase": ["Verify Seed Phrase", "Verify Seed Phrase", "验证种子短语"],
  "Verify message": ["Vérifier le message", "Verificar mensaje", "验证消息"],
  "Version": ["Version", "Versión", "版本"],
  "View Application Log": [
    "View Application Log",
    "View Application Log",
    "查看应用日志",
  ],
  "View seed phrase": ["View seed phrase", "View seed phrase", "查看种子短语"],
  "Vote": ["Vote", "Votar", "投票"],
  "Voted": ["Voté", "Votado", "已投票"],
  "Voting wallet": ["Portefeuille de vote", "Cartera de votación", "投票钱包"],
  "Wallet": ["Wallet", "Wallet", "钱包"],
  "Wallet backup needed": [
    "Wallet backup needed",
    "Wallet backup needed",
    "需要备份钱包",
  ],
  "Wallet created": ["Portefeuille créé", "Monedero creado", "钱包已创建"],
  "Wallet log": ["Journal de portefeuille", "Registro de billetera", "钱包日志"],
  "Wallet name": ["Nom du portefeuille", "Nombre de la billetera", "钱包名称"],
  "Wallet settings": ["Wallet settings", "Wallet settings", "钱包设置"],
  "Wallets": ["Porte-monnaies", "Carteras", "钱包"],
  "Web URL": ["URL Web", "URL Web", "网站URL"],
  "Website": ["Website", "Website", "网站"],
  "Welcome to Cryptopower Wallet.": [
    "Bienvenue dans le portefeuille Cryptopower.",
    "Te damos la bienvenida a la billetera Cryptopower.",
    "欢迎使用 Cryptopower 钱包。",
  ],
  "Welcome to DCR Decentralized Exchange!": [
    "Welcome to DCR Decentralized Exchange!",
    "Welcome to DCR Decentralized Exchange!",
    "欢迎来到DCR去中心化交易所！",
  ],
  "What is Centralized Exchange?": [
    "What is Centralized Exchange?",
    "What is Centralized Exchange?",
    "什么是集中式交易所（CEX）？",
  ],
  "What is Decred Decentralized Exchange?": [
    "What is Decred Decentralized Exchange?",
    "What is Decred Decentralized Exchange?",
    "什么是Decred去中心化交易所（DEX）？",
  ],
  "Write down seed phrase": [
    "Write down seed phrase",
    "Write down seed phrase",
    "写下种子短语",
  ],
  "Yes": ["Oui:", "Sí:", "是"],
  "Your seed phrase backup is verified": [
    "Your seed phrase backup is verified",
    "Your seed phrase backup is verified",
    "您的助记词备份已验证",
  ],
  "enabled": ["activé", "activado", "已启用"],
  "peers": ["pairs", "Compañeros", "节点"],
};

class GioLabel extends StatelessWidget {
  const GioLabel(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Text(translate(context, label));
}
