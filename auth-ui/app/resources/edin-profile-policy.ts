export function validNickname(value: string) {
  return value === value.normalize('NFC') && /^[\p{Script=Cyrillic}\p{Script=Latin}0-9_]{3,24}$/u.test(value);
}
