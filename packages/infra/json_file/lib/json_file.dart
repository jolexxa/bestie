/// One shared notion of reading and atomically writing a JSON document.
library;

export 'src/json_file.dart'
    show readJsonFile, readJsonFileSync, writeJsonFile, writeJsonFileSync;
export 'src/store_result.dart';
