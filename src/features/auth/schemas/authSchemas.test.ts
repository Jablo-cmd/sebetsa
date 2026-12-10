import { describe, expect, it } from 'vitest';
import { loginSchema } from '@/features/auth/schemas/loginSchema';
import { forgotPasswordSchema } from '@/features/auth/schemas/forgotPasswordSchema';
import { resetPasswordSchema } from '@/features/auth/schemas/resetPasswordSchema';

describe('auth schemas', () => {
  it('login trims the email and requires an 8+ character password', () => {
    const ok = loginSchema.safeParse({ email: '  a@b.test ', password: '12345678', rememberMe: false });
    expect(ok.success && ok.data.email).toBe('a@b.test');
    expect(loginSchema.safeParse({ email: 'a@b.test', password: '1234567', rememberMe: false }).success).toBe(false);
    expect(loginSchema.safeParse({ email: 'nope', password: '12345678', rememberMe: false }).success).toBe(false);
  });
  it('forgot password needs a valid email', () => {
    expect(forgotPasswordSchema.safeParse({ email: '' }).success).toBe(false);
    expect(forgotPasswordSchema.safeParse({ email: 'a@b.test' }).success).toBe(true);
  });
  it('reset password requires matching passwords', () => {
    const bad = resetPasswordSchema.safeParse({ password: '12345678', confirmPassword: '12345679' });
    expect(bad.success).toBe(false);
    if (!bad.success) expect(bad.error.issues[0]?.path).toEqual(['confirmPassword']);
    expect(resetPasswordSchema.safeParse({ password: '12345678', confirmPassword: '12345678' }).success).toBe(true);
  });
});
