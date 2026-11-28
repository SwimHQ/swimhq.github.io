/// Not on the web (phones, tests): phone notifications come later.
String status() => 'unsupported';

Future<String?> current() async => null;

Future<String?> turnOn(String publicKey) async => null;

Future<String?> turnOff() async => null;

void listen(void Function() onMessage) {}
