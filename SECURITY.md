# Security & Privacy Policy

## Credential Hygiene

This repository is strictly sanitized for public distribution:
- No Apple signing certificates (`.p12` / `.pfx`), private keys, `.mobileprovision` files, Keychain databases, device UDIDs, or personal Apple Team IDs are committed to Git.
- Cloud API keys entered inside CoreLLM are stored exclusively in the iOS system Keychain on the user's device.
- Release IPAs published on GitHub are unsigned and stripped of provisioning profiles and personal signatures.

## Local Execution & Workspace Tiers

- Local GGUF inference runs fully offline on-device via Metal.
- Cloud API requests are sent only to the provider endpoint explicitly configured by the user.
- Elevated workspace permission tiers (read-only / read-write sandbox research integrations) are intended strictly for debugging on devices you own. Keep read-only or App Sandbox modes enabled for daily use.

## Reporting a Vulnerability

If you discover a security issue in CoreLLM, please open a GitHub Security Advisory or contact the repository maintainer privately before public disclosure.
