import { describe, expect, it } from 'vitest';
import { channelDestinationHint } from '@/features/notifications/utils/channelDestination';

describe('channelDestinationHint', () => {
  const full = { email: 'a@b.test', phone: '+27110000001' };

  it('shows the email or phone messages will be sent to', () => {
    expect(channelDestinationHint('email', full)).toEqual({ destination: 'a@b.test', message: 'Sent to a@b.test' });
    expect(channelDestinationHint('sms', full).destination).toBe('+27110000001');
    expect(channelDestinationHint('whatsapp', full).message).toBe('WhatsApp sent to +27110000001');
  });

  it('warns that nothing is sent when the phone number is missing', () => {
    for (const phone of [null, '', '   ']) {
      const hint = channelDestinationHint('sms', { email: 'a@b.test', phone });
      expect(hint.destination).toBeNull();
      expect(hint.message).toContain('Add a phone number');
    }
  });

  it('warns when there is no email address', () => {
    expect(channelDestinationHint('email', { email: null, phone: '+27110000001' }).destination).toBeNull();
  });
});
