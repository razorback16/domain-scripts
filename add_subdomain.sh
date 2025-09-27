#!/bin/bash

# Function to check if a package is installed
is_package_installed() {
    dpkg -l "$1" &> /dev/null
    return $?
}

# Ensure the script is run with root privileges
if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root. Please try again with 'sudo'."
    exit 1
fi

# Step 0: Install necessary packages if not installed
echo "Checking and installing necessary packages..."

# Update package list
apt-get update

# Check for Nginx, and install if necessary
if ! is_package_installed nginx; then
    apt-get install nginx -y
fi

# Check for Certbot and the Nginx plugin, and install if necessary
# if ! is_package_installed certbot || ! is_package_installed python3-certbot-nginx; then
#     apt-get install certbot python3-certbot-nginx -y
# fi

# Ensure the options-ssl-nginx.conf file exists
if [ ! -f /etc/letsencrypt/options-ssl-nginx.conf ]; then
    echo "Downloading options-ssl-nginx.conf..."
    mkdir -p /etc/letsencrypt
    wget https://raw.githubusercontent.com/certbot/certbot/master/certbot-nginx/certbot_nginx/_internal/tls_configs/options-ssl-nginx.conf -O /etc/letsencrypt/options-ssl-nginx.conf
fi

# Ensure the ssl-dhparams.pem file exists
if [ ! -f /etc/letsencrypt/ssl-dhparams.pem ]; then
    echo "Downloading ssl-dhparams.pem..."
    wget https://raw.githubusercontent.com/certbot/certbot/master/certbot/certbot/ssl-dhparams.pem -O /etc/letsencrypt/ssl-dhparams.pem
fi

# Step 1: Ask for the subdomain name and service port
read -p "Enter your subdomain name (e.g., subdomain.example.com): " SUBDOMAIN
read -p "Enter the port your service is running on (e.g., 5000): " SERVICE_PORT

# Create Nginx server block without SSL
CONFIG_PATH="/etc/nginx/sites-available/$SUBDOMAIN"
ENABLED_PATH="/etc/nginx/sites-enabled/$SUBDOMAIN"

# Check if configuration or symlink already exists
if [ -f "$CONFIG_PATH" ] || [ -L "$ENABLED_PATH" ]; then
    echo "Error: Configuration for $SUBDOMAIN already exists. Please remove the existing configuration or choose a different subdomain."
    exit 1
fi

cat > "$CONFIG_PATH" << EOF
server {
    server_name $SUBDOMAIN;

    location / {
        proxy_pass http://localhost:$SERVICE_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_cache_bypass \$http_upgrade;

        # Disable buffering for streaming responses
        proxy_buffering off;
        proxy_cache off;
        proxy_request_buffering off;

        # increase timeout values
        proxy_read_timeout 3600;
        proxy_send_timeout 3600;
    }

    listen 80;
}
EOF

# Enable the new configuration
ln -s "$CONFIG_PATH" /etc/nginx/sites-enabled/
nginx -t && systemctl reload nginx
echo "Nginx configuration for $SUBDOMAIN has been added and enabled."

# Step 2: Prompt user to update DNS
echo "Please ensure that the DNS settings for $SUBDOMAIN are correctly configured to point to this server's IP address."
read -p "Press Enter to continue after you've confirmed the DNS settings..."

# Step 3: Run Certbot to obtain the certificate using nginx plugin
echo "Obtaining and installing SSL certificate for $SUBDOMAIN..."
certbot --nginx -d "$SUBDOMAIN"

# Update Nginx configuration to enable SSL
cat > "$CONFIG_PATH" << EOF
server {
    server_name $SUBDOMAIN;

    location / {
        proxy_pass http://localhost:$SERVICE_PORT;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_cache_bypass \$http_upgrade;

        # Disable buffering for streaming responses
        proxy_buffering off;
        proxy_cache off;
        proxy_request_buffering off;

        # increase timeout values
        proxy_read_timeout 3600;
        proxy_send_timeout 3600;
    }

    listen 443 ssl; # managed by Certbot
    ssl_certificate /etc/letsencrypt/live/$SUBDOMAIN/fullchain.pem; # managed by Certbot
    ssl_certificate_key /etc/letsencrypt/live/$SUBDOMAIN/privkey.pem; # managed by Certbot
    include /etc/letsencrypt/options-ssl-nginx.conf; # managed by Certbot
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem; # managed by Certbot
}

server {
    if (\$host = $SUBDOMAIN) {
        return 301 https://\$host\$request_uri;
    } # managed by Certbot

    listen 80;
    server_name $SUBDOMAIN;
    return 404; # managed by Certbot
}
EOF

# Reload Nginx to apply the SSL certificate
nginx -t && systemctl reload nginx

echo "Setup complete. $SUBDOMAIN is now configured with HTTPS."

