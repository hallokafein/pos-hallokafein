import { photoKeyFor, sameBytes } from './migrate-rnd-photos.js';

describe('migrate-rnd-photos', () => {
  it('membuat kunci berkas dari outlet dan uji', () => {
    expect(photoKeyFor('outlet-1', 'trial-1')).toBe('outlet-1/trial-1.bin');
  });

  it('mencocokkan isi berkas', () => {
    expect(sameBytes(Buffer.from('abc'), Buffer.from('abc'))).toBe(true);
    expect(sameBytes(Buffer.from('abc'), Buffer.from('abd'))).toBe(false);
  });
});
