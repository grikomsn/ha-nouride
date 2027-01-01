# Changelog

## 0.8.74

- Nouride 0.8.74. Release notes: [0.8.74](https://github.com/nouverse/nouride/releases/tag/v0.8.74).

## 0.8.73

- Nouride 0.8.73. Release notes: [0.8.73](https://github.com/nouverse/nouride/releases/tag/v0.8.73).

## 0.8.72

- Nouride 0.8.72. Release notes: [0.8.72](https://github.com/nouverse/nouride/releases/tag/v0.8.72).

## 0.8.71

- Nouride 0.8.71. Release notes: [0.8.71](https://github.com/nouverse/nouride/releases/tag/v0.8.71).

## 0.8.70

- Nouride 0.8.70. Release notes: [0.8.70](https://github.com/nouverse/nouride/releases/tag/v0.8.70).

## 0.8.69

- Nouride 0.8.69. Release notes: [0.8.69](https://github.com/nouverse/nouride/releases/tag/v0.8.69).

## 0.8.68

- Nouride 0.8.68. Release notes: [0.8.68](https://github.com/nouverse/nouride/releases/tag/v0.8.68).

## 0.8.67

- Nouride 0.8.67. Release notes: [0.8.67](https://github.com/nouverse/nouride/releases/tag/v0.8.67).

## 0.8.66

- Nouride 0.8.66. Release notes: [0.8.65](https://github.com/nouverse/nouride/releases/tag/v0.8.65), [0.8.66](https://github.com/nouverse/nouride/releases/tag/v0.8.66).

## 0.8.64

- Nouride 0.8.64. Release notes: [0.8.64](https://github.com/nouverse/nouride/releases/tag/v0.8.64).

## 0.8.63

- Nouride 0.8.63. Release notes: [0.8.63](https://github.com/nouverse/nouride/releases/tag/v0.8.63).

## 0.8.62

- Nouride 0.8.62. Release notes: [0.8.62](https://github.com/nouverse/nouride/releases/tag/v0.8.62).

## 0.8.61

- Nouride 0.8.61. Release notes: [0.8.60](https://github.com/nouverse/nouride/releases/tag/v0.8.60), [0.8.61](https://github.com/nouverse/nouride/releases/tag/v0.8.61).

## 0.8.59

- Nouride 0.8.59. Release notes: [0.8.59](https://github.com/nouverse/nouride/releases/tag/v0.8.59).

## 0.8.58

- Nouride 0.8.58. Release notes: [0.8.58](https://github.com/nouverse/nouride/releases/tag/v0.8.58).

## 0.8.57

- Nouride 0.8.57. Release notes: [0.8.55](https://github.com/nouverse/nouride/releases/tag/v0.8.55), [0.8.56](https://github.com/nouverse/nouride/releases/tag/v0.8.56), [0.8.57](https://github.com/nouverse/nouride/releases/tag/v0.8.57).

## 0.8.54

- Nouride 0.8.54. Release notes: [0.8.54](https://github.com/nouverse/nouride/releases/tag/v0.8.54).

## 0.8.53

- Nouride 0.8.53. Release notes: [0.8.51](https://github.com/nouverse/nouride/releases/tag/v0.8.51), [0.8.52](https://github.com/nouverse/nouride/releases/tag/v0.8.52), [0.8.53](https://github.com/nouverse/nouride/releases/tag/v0.8.53).

## 0.8.50

- First release, based on the official Nouride image 0.8.50 (Community
  edition, with the Nougate gateway off until chosen).
- Everything Nouride keeps is in the app's data folder, mounted at
  `/app/.nouride`, and is included in Home Assistant backups.
- The app's options and Tailscale state stay readable by root only, out of
  reach of the `bun` user that the daemon and the agents' commands run as.
- `reset_users` gets you back in once if the first-run password is lost.
- Built-in cloudflared 2026.11.2 (Cloudflare Tunnel, token mode).
- Built-in Tailscale v1.104.7 (separate node, Serve or Funnel).
- Options for the public address, log level and system packages, plus any
  other Nouride setting through `env_vars`.
- Base images pinned by digest.
