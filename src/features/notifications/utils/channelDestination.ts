export type ExternalChannel = 'email' | 'sms' | 'whatsapp';

export interface ChannelDestinationHint {
  /** Where messages on this channel will be sent, or null when nothing can be sent. */
  destination: string | null;
  /** Plain-language explanation shown under the channel. */
  message: string;
}

/**
 * Deliveries are addressed from the email and phone number on the user's profile
 * (see the enqueue trigger). Telling the user exactly where messages will go, or
 * that nothing can be sent because the number is missing, avoids a silent no-op.
 */
export function channelDestinationHint(
  channel: ExternalChannel,
  profile: { email: string | null; phone: string | null },
): ChannelDestinationHint {
  const email = profile.email?.trim() || null;
  const phone = profile.phone?.trim() || null;

  if (channel === 'email') {
    return email
      ? { destination: email, message: `Sent to ${email}` }
      : { destination: null, message: 'No email address on your profile, so nothing can be sent.' };
  }
  const label = channel === 'sms' ? 'SMS' : 'WhatsApp';
  return phone
    ? { destination: phone, message: `${label} sent to ${phone}` }
    : { destination: null, message: `Add a phone number in My Profile to receive ${label}. Until then nothing is sent.` };
}
