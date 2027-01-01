final _component = RegExp(r'^[a-zA-Z0-9_-]{1,128}$');

bool validSessionId(String id) => _component.hasMatch(id);
