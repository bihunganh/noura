import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/vietnamese_draft.dart';

void main() {
  const cases = <String, String>{
    '  Thêm   HAI LẠNG thịt ba chỉ, bữa hai!  ':
        'them 2 lang thit ba chi, bua 2!',
    'bữa số ba một trăm rưỡi gam cơm': 'bua so 3 150 gam com',
    'Bữa thứ hai lúc ba giờ': 'bua thu hai luc ba gio',
    'bữa phụ; bữa trưa; bữa 1': 'bua phu; bua trua; bua 1',
    'Gà nướng chín, chuối chín và gạo tám':
        'ga nuong chin, chuoi chin va gao tam',
    'Gạo tám hai lạng, cơm chín một trăm gam':
        'gao tam 2 lang, com chin 100 gam',
    'Cơm chín 125g, trứng chín hai quả': 'com chin 125g, trung chin 2 qua',
    'Bánh mì hai ổ, một cốc sữa': 'banh mi 2 o, 1 coc sua',
    'Một trăm lẻ năm gam': '105 gam',
    'Hai trăm linh bốn gram': '204 gram',
    'Bốn trăm bảy mươi mốt gam': '471 gam',
    'Hai mươi tư lần': '24 lan',
    'Mười lăm lần': '15 lan',
    'Ba nghìn hai trăm năm mươi gam': '3250 gam',
    'Một nghìn rưỡi gam': '1500 gam',
    'Ghi sáu mươi phẩy năm kg.': 'ghi 60.5 kg.',
    'Bảy mươi phẩy không năm ký': '70.05 ky',
    'hai phẩy hai mươi lăm kg': '2.25 kg',
    'Chín phẩy năm ký': '9.5 ky',
    'Chín rưỡi kg': '9.5 kg',
    'Chuối chín bữa hai': 'chuoi chin bua 2',
    'Số hai, hai hiệp chín lần': 'so 2, 2 hiep 9 lan',
    'Một rưỡi kg': '1.5 kg',
    'ba hiep moi hiep tam lan': '3 hiep moi hiep 8 lan',
    'ba hiệp mỗi hiệp tám lần': '3 hiep moi hiep 8 lan',
    'Đẩy ngực với thanh đòn 60,5 kg × tám lần':
        'day nguc voi thanh don 60,5 kg × 8 lan',
    'Kéo tạ đơn một bên': 'keo ta don 1 ben',
    'Hai bên: ba x tám': '2 ben: 3 x 8',
    'Sáu mươi ký\r\nba hiệp\nmỗi hiệp tám lần': '60 ky; 3 hiep; moi hiep 8 lan',
    '  70.50 kg, 72,25 cm; 15/12/2026!': '70.50 kg, 72,25 cm; 15/12/2026!',
    'Không ghi, tôi chưa ăn.': 'khong ghi, toi chua an.',
    'Từ từ, làm chậm. Muối và đường': 'tu tu, lam cham. muoi va duong',
    'Hai ba kg': 'hai ba kg',
    'một trăm hai gam': 'mot tram hai gam',
    'ba phẩy phẩy năm kg': 'ba phay phay nam kg',
    'Một hoặc hai lạng': 'mot hoac 2 lang',
    '70,5.0 kg': '70,5.0 kg',
    'Năm 2026': 'nam 2026',
    '': '',
  };
  for (final (i, entry) in cases.entries.indexed) {
    test('Vietnamese draft $i: ${entry.value}', () {
      expect(normalizeVietnameseDraft(entry.key), entry.value);
    });
  }
}
