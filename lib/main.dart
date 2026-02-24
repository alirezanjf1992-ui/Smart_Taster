import 'package:flutter/material.dart';
import 'package:modbus_client/modbus_client.dart';
import 'package:modbus_client_tcp/modbus_client_tcp.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const RaumbediengeraetApp());
}

class RaumbediengeraetApp extends StatelessWidget {
  const RaumbediengeraetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'GLR Smart Controller',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF0D47A1),
        brightness: Brightness.light,
      ),
      home: const HomePage(),
    );
  }
}

const List<ModbusElementType> modbusTypes = [
  ModbusElementType.holdingRegister,
  ModbusElementType.inputRegister,
  ModbusElementType.coil,
  ModbusElementType.discreteInput,
];

// Helper to fix the '.name' error in older packages
String getEnumName(ModbusElementType type) {
  return type.toString().split('.').last;
}

class ModbusConfig {
  String key, name, ip;
  int unitId, register;
  ModbusElementType type;

  ModbusConfig({
    required this.key, required this.name,
    this.ip = '192.168.1.100', this.unitId = 1,
    this.register = 0, required this.type,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int temperatur = 0;
  int thermostatOffset = 0;
  bool presence = false, heizung = false;

  String appPassword = "1234";
  int sessionTimeoutMinutes = 1;
  DateTime? lastAuthTime;

  final tempCfg = ModbusConfig(key: 'temp', name: 'Ambient Temp', register: 0, type: ModbusElementType.inputRegister);
  final thermCfg = ModbusConfig(key: 'therm', name: 'Temperature Setpoint', register: 1, type: ModbusElementType.holdingRegister);
  final presCfg = ModbusConfig(key: 'pres', name: 'Occupancy', register: 2, type: ModbusElementType.coil);
  final heizCfg = ModbusConfig(key: 'heiz', name: 'Heating Mode', register: 3, type: ModbusElementType.discreteInput);

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    await loadSettings();
    refreshAll();
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      appPassword = prefs.getString('app_password') ?? "1234";
      sessionTimeoutMinutes = prefs.getInt('session_timeout') ?? 1;
    });

    final configs = [tempCfg, thermCfg, presCfg, heizCfg];
    for (var cfg in configs) {
      cfg.ip = prefs.getString('${cfg.key}_ip') ?? cfg.ip;
      cfg.unitId = prefs.getInt('${cfg.key}_unitId') ?? cfg.unitId;
      cfg.register = prefs.getInt('${cfg.key}_reg') ?? cfg.register;
      int? typeIdx = prefs.getInt('${cfg.key}_type');
      if (typeIdx != null) cfg.type = modbusTypes[typeIdx];
    }
  }

  bool _isSessionValid() {
    if (lastAuthTime == null) return false;
    final difference = DateTime.now().difference(lastAuthTime!);
    return difference.inMinutes < sessionTimeoutMinutes;
  }

  void _verifyAccess({required VoidCallback onSuccess}) {
    if (_isSessionValid()) {
      onSuccess();
      return;
    }

    TextEditingController passCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Engineer Access"),
        content: TextField(
          controller: passCtrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: "Enter Password",
            prefixIcon: Icon(Icons.lock_outline),
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text("CANCEL")),
          FilledButton(
            onPressed: () {
              if (passCtrl.text == appPassword) {
                setState(() => lastAuthTime = DateTime.now());
                Navigator.pop(context);
                onSuccess();
              } else {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Invalid Credentials"), backgroundColor: Colors.redAccent));
              }
            },
            child: const Text("UNLOCK"),
          ),
        ],
      ),
    );
  }

  Future<int> readValue(ModbusConfig cfg) async {
    try {
      final client = ModbusClientTcp(cfg.ip, unitId: cfg.unitId);
      final reg = ModbusInt16Register(name: 'read', type: cfg.type, address: cfg.register);
      await client.connect();
      await client.send(reg.getReadRequest());
      await client.disconnect();
      return (reg.value ?? 0).toInt();
    } catch (e) {
      debugPrint("Read Error: $e");
      return 0;
    }
  }

  Future<void> writeValue(ModbusConfig cfg, int val) async {
    try {
      final client = ModbusClientTcp(cfg.ip, unitId: cfg.unitId);
      final reg = ModbusInt16Register(name: 'write', type: cfg.type, address: cfg.register);
      await client.connect();
      await client.send(reg.getWriteRequest(val));
      await client.disconnect();
    } catch (e) {
      debugPrint("Write Error: $e");
    }
  }

  Future<void> refreshAll() async {
    temperatur = await readValue(tempCfg);
    thermostatOffset = await readValue(thermCfg);
    presence = (await readValue(presCfg)) == 1;
    heizung = (await readValue(heizCfg)) == 1;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    int displayTemp = thermostatOffset + 21;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA),
      appBar: AppBar(
        title: const Text('Smart Controller', style: TextStyle(fontWeight: FontWeight.w800)),
        centerTitle: true,
        actions: [
          IconButton(icon: const Icon(Icons.admin_panel_settings_rounded), onPressed: () => _verifyAccess(onSuccess: _openGeneralSettings)),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: refreshAll),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 15),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0D47A1), Color(0xFF1976D2)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(30),
                boxShadow: [BoxShadow(color: Colors.blue.withOpacity(0.3), blurRadius: 15, offset: const Offset(0, 8))],
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text("GL", style: TextStyle(color: Colors.white, fontSize: 48, fontWeight: FontWeight.w900, letterSpacing: 2)),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(8)),
                        child: const Text("R", style: TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  const Text("INDUSTRIAL SOLUTIONS", style: TextStyle(color: Colors.white70, fontSize: 12, letterSpacing: 3, fontWeight: FontWeight.bold)),
                  const Divider(color: Colors.white24, height: 30, indent: 50, endIndent: 50),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _statusBadge(Icons.circle, "SYSTEM ACTIVE", Colors.greenAccent),
                      const SizedBox(width: 20),
                      _statusBadge(Icons.lock_outline_rounded, "SECURE MODE", Colors.white),
                    ],
                  ),
                  const SizedBox(height: 15),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Text("Dev: A.Najafi", style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 10, fontStyle: FontStyle.italic)),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildCard('Ambient Temp', '$temperatur °C', null, const Icon(Icons.wb_sunny_rounded, color: Colors.orangeAccent), tempCfg),
                _buildThermostatCard(displayTemp),
                _buildCard('Occupancy', null, Switch(value: presence, onChanged: (v) { setState(() => presence = v); writeValue(presCfg, v ? 1 : 0); }), const Icon(Icons.person_pin_circle_rounded, color: Colors.blueAccent), presCfg),
                _buildCard('Heating Mode', heizung ? 'ON' : 'OFF', null, Icon(Icons.fireplace_rounded, color: heizung ? Colors.redAccent : Colors.grey), heizCfg),
              ]),
            ),
          )
        ],
      ),
    );
  }

  Widget _statusBadge(IconData icon, String label, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w500)),
      ],
    );
  }

  Widget _buildThermostatCard(int displayTemp) {
    return Card(
      elevation: 0, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: Colors.grey.shade200)),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.indigo.shade50, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.ac_unit_rounded, color: Colors.indigo)),
              title: const Text('Temperature Setpoint', style: TextStyle(fontWeight: FontWeight.bold)),
              trailing: Text('$displayTemp °C', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: Color(0xFF1A237E))),
            ),
            Slider(
              min: -5, max: 5, divisions: 10, value: thermostatOffset.toDouble(),
              onChanged: (v) => setState(() => thermostatOffset = v.round()),
              onChangeEnd: (v) => writeValue(thermCfg, v.round()),
            ),
            Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => _verifyAccess(onSuccess: () => _openIndividualSettings(thermCfg)), icon: const Icon(Icons.settings_suggest_rounded, size: 18), label: const Text("Config"))),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(String title, String? value, Widget? trailing, Widget leading, ModbusConfig cfg) {
    return Card(
      elevation: 0, color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: Colors.grey.shade200)),
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        leading: Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(12)), child: leading),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: value != null ? Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)) : null,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (trailing != null) trailing,
          IconButton(icon: const Icon(Icons.settings_outlined, color: Colors.grey, size: 20), onPressed: () => _verifyAccess(onSuccess: () => _openIndividualSettings(cfg))),
        ]),
      ),
    );
  }

  void _openGeneralSettings() {
    Navigator.push(context, MaterialPageRoute(builder: (context) => GeneralSettingsPage(
      currentPassword: appPassword, currentTimeout: sessionTimeoutMinutes,
      onSave: (newPass, newTimeout) async {
        setState(() { appPassword = newPass; sessionTimeoutMinutes = newTimeout; });
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('app_password', newPass);
        await prefs.setInt('session_timeout', newTimeout);
      },
    )));
  }

  void _openIndividualSettings(ModbusConfig config) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => IndividualSettingsPage(config: config))).then((_) => setState(() {}));
  }
}

class GeneralSettingsPage extends StatefulWidget {
  final String currentPassword; final int currentTimeout; final Function(String, int) onSave;
  const GeneralSettingsPage({super.key, required this.currentPassword, required this.currentTimeout, required this.onSave});
  @override State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  late TextEditingController _passCtrl, _timeCtrl;
  @override void initState() {
    super.initState();
    _passCtrl = TextEditingController(text: widget.currentPassword);
    _timeCtrl = TextEditingController(text: widget.currentTimeout.toString());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("Master Configuration")),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          TextField(controller: _passCtrl, decoration: InputDecoration(labelText: "New Admin Password", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)))),
          const SizedBox(height: 20),
          TextField(controller: _timeCtrl, decoration: InputDecoration(labelText: "Session Timeout (Minutes)", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))), keyboardType: TextInputType.number),
          const SizedBox(height: 40),
          FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: () { widget.onSave(_passCtrl.text, int.tryParse(_timeCtrl.text) ?? 1); if (mounted) Navigator.pop(context); },
              icon: const Icon(Icons.save_as_rounded), label: const Text("SAVE MASTER SETTINGS")
          ),
        ]),
      ),
    );
  }
}

class IndividualSettingsPage extends StatefulWidget {
  final ModbusConfig config;
  const IndividualSettingsPage({super.key, required this.config});
  @override State<IndividualSettingsPage> createState() => _IndividualSettingsPageState();
}

class _IndividualSettingsPageState extends State<IndividualSettingsPage> {
  late TextEditingController _ipCtrl, _unitIdCtrl, _regCtrl;
  late ModbusElementType _selectedType;

  @override void initState() {
    super.initState();
    _ipCtrl = TextEditingController(text: widget.config.ip);
    _unitIdCtrl = TextEditingController(text: widget.config.unitId.toString());
    _regCtrl = TextEditingController(text: widget.config.register.toString());
    _selectedType = widget.config.type;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.config.name} Config')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        TextField(controller: _ipCtrl, decoration: InputDecoration(labelText: "Device IP", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)))),
        const SizedBox(height: 16),
        TextField(controller: _unitIdCtrl, decoration: InputDecoration(labelText: "Unit ID", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))), keyboardType: TextInputType.number),
        const SizedBox(height: 16),
        TextField(controller: _regCtrl, decoration: InputDecoration(labelText: "Register Address", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))), keyboardType: TextInputType.number),
        const SizedBox(height: 16),
        DropdownButtonFormField<ModbusElementType>(
          value: _selectedType,
          decoration: InputDecoration(labelText: "Register Type", border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          items: modbusTypes.map((t) => DropdownMenuItem(value: t, child: Text(getEnumName(t)))).toList(),
          onChanged: (val) => setState(() => _selectedType = val!),
        ),
        const SizedBox(height: 32),
        FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(60), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            onPressed: () async {
              widget.config.ip = _ipCtrl.text; widget.config.unitId = int.tryParse(_unitIdCtrl.text) ?? 1;
              widget.config.register = int.tryParse(_regCtrl.text) ?? 0; widget.config.type = _selectedType;
              final prefs = await SharedPreferences.getInstance();
              await prefs.setString('${widget.config.key}_ip', widget.config.ip);
              await prefs.setInt('${widget.config.key}_unitId', widget.config.unitId);
              await prefs.setInt('${widget.config.key}_reg', widget.config.register);
              await prefs.setInt('${widget.config.key}_type', modbusTypes.indexOf(_selectedType));
              if (mounted) Navigator.pop(context);
            },
            child: const Text('APPLY CONFIGURATION')
        ),
      ]),
    );
  }
}