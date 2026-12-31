import 'package:intentions/intentions.dart';
import 'package:path/path.dart' as p;

/// English voices shipped in the local speech pack.
@model
enum SpeechVoice {
  alfie('Alfie', 'en-gb', 'X6NceqF285Gr04gb'),
  azgorath('Azgorath', 'characters', 'dGyGDKo2osj7h3s7'),
  brooklyn('Brooklyn', 'en-us', 'D6COLz20Hw7uh3UK'),
  bryony('Bryony', 'en-gb', 'gfP44RlHwr2kEwk7'),
  captainSilasBlackwater(
    'Captain Silas Blackwater',
    'characters',
    'xPDpsV3F592srkjA',
  ),
  delia('Delia', 'en-us', 'nGzMHMPAWGaJFHOo'),
  easton('Easton', 'en-us', 'LMDIYE0Oa377Qh6Z'),
  edwin('Edwin', 'en-gb', 'zUCxzrOrugTSis03'),
  elodieRose('Elodie-Rose', 'en-gb', 'y9bQqIDnyxwqK01t'),
  everly('Everly', 'en-us', 'vjFyp2BcCyTlUmYb'),
  fairyGodmother('Fairy Godmother', 'characters', 'QXNr0SvkukLB4wPq'),
  fennickTheYoungElf('Fennick the Young Elf', 'characters', 'cXoIXJ2llS8S0WOW'),
  freya('Freya', 'en-gb', 'GgfEkEJtxZR7gnpy'),
  grubTheOgre('Grub the Ogre', 'characters', 'cYtsRSxV5q9IMehn'),
  hadley('Hadley', 'en-us', 'bXwrkHhURL1VFJdG'),
  harper('Harper', 'en-us', '4SZHfMpw-p46Ywgs'),
  hugh('Hugh', 'en-gb', 'YyKcxPG7iIgS3jsK'),
  imogen('Imogen', 'en-gb', 'gDT1nz7Ie36ZhL-C'),
  juniper('Juniper', 'en-us', 'NIWIOv5vTi5eRMj8'),
  lottie('Lottie', 'en-gb', 'm9MxpY6IUGXtWp76'),
  maeve('Maeve', 'en-gb', '6PWnV0Nq4wu7RVBT'),
  marlowe('Marlowe', 'en-us', 'Bla6SbVMczYnOhfK'),
  masterAldric('Master Aldric', 'characters', 'gSgG5Tor0GPEnqzC'),
  micah('Micah', 'en-us', '40QrMVgAxFiUnP9f'),
  miles('Miles', 'en-us', 'd9XCyhjo4JhkHF1d'),
  morwennaOfTheDeep('Morwenna of the Deep', 'characters', 'nOykTmcH9ydsGGIc'),
  oldMortlake('Old Mortlake', 'characters', 'lX3LavMNdlIbgEHH'),
  pippa('Pippa', 'en-gb', 'uem82D50GRv2Dwma'),
  preston('Preston', 'en-us', 'qIxlZ7Ei8KvWlyQH'),
  reuben('Reuben', 'en-gb', 'CF0NgaMwHMMrHZn0'),
  russell('Russell', 'en-us', '_6Aslh2DxfmnRLmP'),
  sirBramwell('Sir Bramwell', 'characters', 'y2eiKxtQo2B67deU'),
  spencer('Spencer', 'en-gb', 'JOW0vchyswkQUMDS'),
  sterling('Sterling', 'en-us', '6MFfc37kq0sBjBjy'),
  teddy('Teddy', 'en-gb', 'Zn7g6NxLqXlJb7Qi'),
  theSnowQueen('The Snow Queen', 'characters', 'NIWoEurJHMJjyUTe'),
  theThingUnderTheStairs(
    'The Thing Under the Stairs',
    'characters',
    'GXaSqMEmOg12OIYb',
  ),
  tilly('Tilly', 'en-gb', '4rdlkbxRv4m3UQTW'),
  toby('Toby', 'en-gb', 'dME3IWyZBvmh1n1q'),
  trevor('Trevor', 'en-us', '0zLApsZfVLLNaEGl'),
  vyrmathraxTheAncient(
    'Vyrmathrax the Ancient',
    'characters',
    'xO8xQo3BrB8FuI6J',
  ),
  zoey('Zoey', 'en-us', 'NbpkqMVS3CJeq2j8');

  const SpeechVoice(this.label, this.locale, this.id);

  static const SpeechVoice defaultVoice = tilly;

  final String label;
  final String locale;
  final String id;

  String get filename => '$id.safetensors';

  String pathIn(String directory) => p.join(directory, filename);
}
