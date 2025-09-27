#!/bin/bash

# Ensure the script is run with root privileges
if [ "$(id -u)" -ne 0 ]; then
  echo "This script must be run as root. Please try again with 'sudo'."
  exit 1
fi

# Ask for the subdomain name
read -p "Enter the subdomain name you want to remove (e.g., subdomain.example.com): " SUBDOMAIN

# Define paths
CONFIG_PATH="/etc/nginx/sites-available/$SUBDOMAIN"
ENABLED_PATH="/etc/nginx/sites-enabled/$SUBDOMAIN"

# Check if the Nginx configuration exists
if [ ! -f "$CONFIG_PATH" ]; then
  echo "Error: Configuration for $SUBDOMAIN not found."
  exit 1
fi

# Remove Nginx configuration
echo "Removing Nginx configuration for $SUBDOMAIN..."
rm -f "$CONFIG_PATH"
rm -f "$ENABLED_PATH"

# Reload Nginx
nginx -t && systemctl reload nginx

# Revoke and delete the SSL certificate
echo "Revoking and removing SSL certificate for $SUBDOMAIN..."
certbot revoke --cert-name "$SUBDOMAIN" --delete-after-revoke

# Remove any remaining certificate files
rm -rf "/etc/letsencrypt/live/$SUBDOMAIN"
rm -rf "/etc/letsencrypt/archive/$SUBDOMAIN"
rm -f "/etc/letsencrypt/renewal/$SUBDOMAIN.conf"

echo "Subdomain $SUBDOMAIN has been removed from Nginx configuration."
echo "SSL certificate for $SUBDOMAIN has been revoked and deleted."
echo "Please remember to update your DNS settings if necessary."

# Reload Nginx one more time to ensure all changes are applied
nginx -t && systemctl reload nginx

echo "Cleanup complete."
