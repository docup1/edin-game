const paths = {
  play: 'M6 4 20 12 6 20Z',
  book: 'M12 6Q7 3 2 5V20Q7 18 12 21Q17 18 22 20V5Q17 3 12 6V21',
  settings:
    'M3 6H8M12 6H21M3 18H13M17 18H21M3 12H14M18 12H21M8 4H12V8H8ZM14 10H18V14H14ZM13 16H17V20H13Z',
  search: 'M17 10a7 7 0 1 1-14 0 7 7 0 1 1 14 0ZM15 15L22 22',
  profile: 'M16 7a4 4 0 1 1-8 0 4 4 0 1 1 8 0ZM4 21a8 7 0 0 1 16 0Z',
  menu: 'M3 5H21M3 12H21M3 19H21',
  discard: 'M9 4 3 10 9 16M3 10H14Q21 10 21 16Q21 20 16 20',
  cards: 'M8 6H21V22H8ZM5 17H3V2H16',
  shield: 'M12 2 21 6Q21 17 12 22Q3 17 3 6ZM8 12 11 15 16 9',
  steal: 'M2 7Q7 5 12 9Q17 5 22 7Q22 23 12 16Q2 23 2 7ZM6 11 9 12M18 11 15 12',
  star: 'M12 2 15 9 22 10 17 15 18 22 12 18 6 22 7 15 2 10 9 9Z',
  lock: 'M5 10H19V21H5ZM8 10V7a4 4 0 0 1 8 0V10M12 15V17',
  plus: 'M12 3V21M3 12H21',
};
export function Icon({ name }: { name: keyof typeof paths }) {
  return (
    <svg
      className="edin-icon"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      strokeLinejoin="round"
      strokeLinecap="round"
      aria-hidden="true"
    >
      <path d={paths[name]} />
    </svg>
  );
}
