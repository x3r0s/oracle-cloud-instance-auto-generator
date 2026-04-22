# oracle-cloud-instance-auto-generator

Automates Oracle Cloud ARM instance creation by retrying periodically until capacity becomes available.

Oracle's free tier ARM instances (4 OCPU / 24GB RAM) are notoriously hard to provision due to constant "Out of host capacity" errors. This script keeps trying at a set interval and notifies you via Discord when the instance is finally created.

**[한국어 문서](./README.KO.md)**

---

## How it works

1. Calls `oci compute instance launch` with your configuration
2. If the region is out of capacity, waits for the configured interval and retries
3. On success, sends a Discord notification and exits
4. Logs everything to a daily rotating file under `logs/`

By default the script runs in the foreground. Pass `--background` to detach it.

---

## Requirements

- One of the following:
  - [OCI CLI](https://docs.oracle.com/en-us/iaas/Content/API/SDKDocs/cliinstall.htm) installed natively
  - [Docker](https://docs.docker.com/engine/install/) (uses `ghcr.io/oracle/oci-cli:latest`)
- An Oracle Cloud account with free tier access
- OCI API key configured at `~/.oci/config`
- An SSH key pair

---

## Setup

### 1. OCI API key

Go to **Oracle Cloud Console → Profile (top right) → My profile → API keys → Add API key**.

Select "Generate API key pair", download the private key, then click Add. Copy the configuration snippet shown in the popup — you'll need the values for your `~/.oci/config`.

Save the private key:

```bash
mkdir -p ~/.oci
cp ~/Downloads/oci_api_key.pem ~/.oci/oci_api_key.pem
chmod 600 ~/.oci/oci_api_key.pem
```

Create `~/.oci/config`:

```
[DEFAULT]
user=ocid1.user.oc1..xxxx
fingerprint=xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx
tenancy=ocid1.tenancy.oc1..xxxx
region=ap-chuncheon-1
key_file=/oracle/.oci/oci_api_key.pem
```

> **Note:** If you're using Docker-based OCI CLI, set `key_file` to `/oracle/.oci/oci_api_key.pem` (the path inside the container). If using native OCI CLI, use `~/.oci/oci_api_key.pem`.

### 2. Configure .env

```bash
cp .env.example .env
```

Edit `.env` and fill in your values. At minimum you need:

| Variable | Description |
|---|---|
| `TENANCY_ID` | Your tenancy OCID |
| `IMAGE_ID` | Ubuntu 24.04 ARM image OCID |
| `SUBNET_ID` | Subnet OCID to attach the instance to |
| `AVAILABILITY_DOMAIN` | Availability domain name |
| `PATH_TO_PUBLIC_SSH_KEY` | Path to your SSH public key |

Run the helper script to find `IMAGE_ID`, `SUBNET_ID`, and `AVAILABILITY_DOMAIN`:

```bash
./get-ids.sh
```

### 3. Run

```bash
# Foreground (default)
./create-instance.sh

# Background — detaches automatically, writes to logs/YYYY-MM-DD.log
./create-instance.sh --background
```

Output language defaults to English. Pass `--lang=ko` for Korean — this also affects Discord notification messages.

```bash
./create-instance.sh --lang=ko --background
```

To follow the background log:

```bash
tail -f logs/$(date '+%Y-%m-%d').log
```

To stop the background process:

```bash
kill $(cat .pid)
```

---

## Configuration reference

All options are set in `.env`. See `.env.example` for the full list with comments.

| Variable | Default | Description |
|---|---|---|
| `TENANCY_ID` | — | Tenancy OCID (required) |
| `IMAGE_ID` | — | OS image OCID (required) |
| `SUBNET_ID` | — | Subnet OCID (required) |
| `AVAILABILITY_DOMAIN` | — | Availability domain (required) |
| `PATH_TO_PUBLIC_SSH_KEY` | — | SSH public key path (required) |
| `INSTANCE_NAME` | `multipurpose-instance` | Display name for the instance |
| `SHAPE` | `VM.Standard.A1.Flex` | Compute shape |
| `OCPUS` | `4` | Number of OCPUs |
| `MEMORY_GB` | `24` | Memory in GB |
| `BOOT_VOLUME_GB` | `200` | Boot volume size in GB |
| `ASSIGN_PUBLIC_IP` | `true` | Assign a public IP |
| `RETRY_INTERVAL` | `600` | Seconds between attempts |
| `OCI_CONFIG_DIR` | `~/.oci` | Directory containing your OCI config and key |
| `OCI_DOCKER_IMAGE` | `ghcr.io/oracle/oci-cli:latest` | Docker image to use when native OCI CLI is unavailable |
| `OS_NAME` | `Canonical Ubuntu` | OS name filter for `get-ids.sh` |
| `OS_VERSION` | `24.04` | OS version filter for `get-ids.sh` |
| `DISCORD_WEBHOOK_URL` | — | Discord webhook URL for notifications |
| `DISCORD_USER_ID` | — | Discord user ID to mention on events |

### Retry interval

The minimum recommended value is **600 seconds (10 minutes)**. Going lower risks rate limiting or account flagging by Oracle. 30 minutes is the conservative choice if you want to be safe.

### Free tier limits

Oracle's always-free tier includes:
- Up to 4 ARM OCPUs and 24GB RAM total (one or more instances)
- 200GB total boot volume storage

Setting `BOOT_VOLUME_GB=200` is fine if this is your only instance.

---

## Discord notifications

Create a webhook in your Discord server under **Channel Settings → Integrations → Webhooks**.

Set `DISCORD_WEBHOOK_URL` in your `.env`. Optionally set `DISCORD_USER_ID` to get mentioned directly — enable Developer Mode in Discord settings, then right-click your profile and copy your user ID.

Notifications are sent for:
- Script start
- Every retry (with full error detail in a code block)
- Authentication failures
- Quota exceeded
- Successful instance creation

---

## Files

```
.
├── create-instance.sh   # Main script
├── get-ids.sh           # Helper to look up IMAGE_ID, SUBNET_ID, AVAILABILITY_DOMAIN
├── setup.sh             # Interactive OCI config setup helper
├── .env.example         # Configuration template
└── logs/                # Daily log files (created at runtime)
```
