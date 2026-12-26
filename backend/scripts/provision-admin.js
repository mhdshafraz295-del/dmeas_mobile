#!/usr/bin/env node
/**
 * DMEAS — Protected First-Administrator CLI Provisioning Script
 *
 * Security controls:
 * - CLI-only (never exposed over HTTP).
 * - Zero hardcoded credentials or demo accounts.
 * - Uses hidden terminal input for password & confirmation.
 * - Verifies real email ownership via configured SMTP before creating the admin.
 * - Hashes passwords with Argon2id (src/utils/crypto.js).
 * - Prevents duplicate admin accounts with transactional role locking.
 */

import readline from 'node:readline';
import { createDatabasePool } from '../src/config/database.js';
import { getEnv } from '../src/config/env.js';
import { AuditRepository } from '../src/repositories/audit.repository.js';
import {
  AdminProvisionService,
  generateEmailOwnershipCode,
  validateAdminProvisionInput,
} from '../src/services/adminProvision.service.js';
import { EmailService } from '../src/services/email.service.js';

function promptVisible(question) {
  return new Promise((resolve) => {
    const rl = readline.createInterface({
      input: process.stdin,
      output: process.stdout,
    });
    rl.question(question, (answer) => {
      rl.close();
      resolve(answer.trim());
    });
  });
}

/**
 * Reads a password from TTY without echoing characters to the terminal.
 */
function promptHiddenPassword(question) {
  return new Promise((resolve, reject) => {
    if (!process.stdin.isTTY) {
      reject(
        new Error(
          'Hidden password entry requires an interactive terminal (TTY).'
        )
      );
      return;
    }

    process.stdout.write(question);
    const stdin = process.stdin;
    stdin.setRawMode(true);
    stdin.resume();
    stdin.setEncoding('utf8');

    let password = '';

    const onData = (chunk) => {
      for (const ch of chunk) {
        if (ch === '\r' || ch === '\n') {
          stdin.setRawMode(false);
          stdin.pause();
          stdin.removeListener('data', onData);
          process.stdout.write('\n');
          resolve(password);
          return;
        }
        if (ch === '\u0003') {
          // Ctrl+C
          stdin.setRawMode(false);
          stdin.pause();
          stdin.removeListener('data', onData);
          process.stdout.write('\nCancelled.\n');
          process.exit(130);
        }
        if (ch === '\u007f' || ch === '\b') {
          if (password.length > 0) {
            password = password.slice(0, -1);
          }
        } else if (ch >= ' ') {
          password += ch;
        }
      }
    };

    stdin.on('data', onData);
  });
}

async function main() {
  console.log('====================================================');
  console.log('  DMEAS — Secure First-Administrator Provisioning');
  console.log('====================================================\n');

  const env = getEnv();
  const dbPool = createDatabasePool(env);
  const emailService = new EmailService(env);
  const auditRepository = new AuditRepository(dbPool);
  const provisionService = new AdminProvisionService({
    dbPool,
    emailService,
    auditRepository,
  });

  try {
    await provisionService.ensureFirstAdminEligible();

    if (!emailService.isConfigured) {
      throw new Error(
        'Real SMTP credentials are required in C:\\xampp\\dmeas-secrets\\backend.env to verify administrator email ownership.'
      );
    }

    console.log('Verifying SMTP connectivity...');
    await emailService.transporter.verify();
    console.log('SMTP verified.\n');

    const fullName = await promptVisible('Administrator Full Name: ');
    const email = await promptVisible('Administrator Email Address: ');
    const phone = await promptVisible('Administrator Phone Number: ');
    const password = await promptHiddenPassword(
      'Administrator Password (12+ chars, upper/lower/number, hidden): '
    );
    const confirmPassword = await promptHiddenPassword(
      'Confirm Administrator Password (hidden): '
    );

    if (password !== confirmPassword) {
      throw new Error('Passwords do not match.');
    }

    const validated = validateAdminProvisionInput({
      fullName,
      email,
      phone,
      password,
    });
    await provisionService.ensureFirstAdminEligible(validated.email);

    const verificationCode = generateEmailOwnershipCode();
    const ttlMinutes = 10;
    const codeExpiresAtMs = Date.now() + ttlMinutes * 60 * 1000;

    console.log('\nSending email ownership verification code...');
    await provisionService.sendOwnershipVerificationCode({
      fullName: validated.fullName,
      email: validated.email,
      code: verificationCode,
      ttlMinutes,
    });
    console.log(
      `Verification code sent to ${validated.email}. Check your inbox (expires in ${ttlMinutes} minutes).\n`
    );

    let createdAdmin = null;
    for (let attempt = 1; attempt <= 3; attempt += 1) {
      const submittedCode = await promptVisible(
        `Enter verification code (attempt ${attempt}/3): `
      );
      try {
        createdAdmin = await provisionService.createFirstAdmin({
          fullName: validated.fullName,
          email: validated.email,
          phone: validated.phone,
          password: validated.password,
          expectedCode: verificationCode,
          submittedCode,
          codeExpiresAtMs,
        });
        break;
      } catch (err) {
        if (err?.code === 'INVALID_VERIFICATION_CODE' && attempt < 3) {
          console.error('Incorrect code. Please try again.');
          continue;
        }
        throw err;
      }
    }

    if (createdAdmin) {
      console.log('\nFirst administrator provisioned successfully:');
      console.log(`  ID:     ${createdAdmin.id}`);
      console.log(`  Name:   ${createdAdmin.fullName}`);
      console.log(`  Email:  ${createdAdmin.email}`);
      console.log(`  Role:   ${createdAdmin.role}`);
      console.log(`  Status: ${createdAdmin.accountStatus}`);
      console.log('\nYou may now sign in at the DMEAS Admin Portal (/login).');
    }
  } catch (error) {
    console.error(`\nProvisioning aborted: ${error.message}`);
    process.exitCode = 1;
  } finally {
    await dbPool.end();
  }
}

main();
