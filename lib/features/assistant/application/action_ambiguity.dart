// A question or a planned/negated action must not become an ACT handoff.
// Keep "sữa chua", "không đường", and spoken decimal zeros intact.
bool uncertainAction(String s) {
  return RegExp(
    r'\b(?:chua|khong|dung|chang|dinh|sap|se|nen|muon|du tinh|du dinh|chuan bi) '
    r'(?:(?:he|dinh|muon|can|duoc|ghi|lam|di|bat dau|thu|cho minh|giup minh) )*'
    r'(?:an|uong|tap|ghi|them|luu|huy|nang|chong day|day nguc|hit dat|squat|keo xa|thuc hien)\b'
    r'|\b(?:mai se|ngay mai|mai minh|tuan sau|ngay kia|duoc khong|phai khong|hay khong|co nen|lieu|gia su|neu|hoac|hay la|ke hoach|du kien|bo qua|thay vi|khoan ghi|khong phai|huy|xoa)\b'
    r'|\b(?:khong|(?<!sua )(?<!ca )chua|a nhi|nhi|dung khong)[.!]?$|[?？]',
  ).hasMatch(s);
}
