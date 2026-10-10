import { jest } from '@jest/globals';
import { configureCors } from './cors.js';

describe('configureCors', () => {
  it('allows only configured, trimmed origins', () => {
    const enableCors = jest.fn();

    configureCors(
      { enableCors } as never,
      'https://pos.example, https://admin.example',
    );

    expect(enableCors).toHaveBeenCalledWith({
      origin: ['https://pos.example', 'https://admin.example'],
    });
  });

  it.each([undefined, '', ' ,  '])(
    'does not enable cross-origin access when the allowlist is missing or empty (%s)',
    (configuredOrigins) => {
      const enableCors = jest.fn();

      configureCors({ enableCors } as never, configuredOrigins);

      expect(enableCors).not.toHaveBeenCalled();
    },
  );
});
