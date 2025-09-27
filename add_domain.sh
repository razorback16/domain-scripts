#!/bin/bash

# Function to check if a package is installed
is_package_installed() {
    dpkg -l "\$1" &> /dev/null
    return $?
}

# Function to install a package if not already installed
install_package() {
    if ! is_package_installed "\$1"; then
        apt-get install "\$1" -y
    fi
}

# Function to download a file if it doesn't exist
download_file() {
    local file_path="\$1"
    local url="\$2"
    if [ ! -f "$file_path" ]; then
        echo "Downloading $(basename "$file_path")..."
        wget "$url" -O "$file_path"
    fi
}

# Function to create Nginx configuration
create_nginx_config() {
    local domain="\$1"
    local service_port="\$2"
    local config_path="/etc/nginx/sites-available/$domain"

    cat > "$config_path" << EOF
server {
    server_name $domain www.$domain;

    location / {
        proxy_pass http://localhost:$service_port;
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

    ln -s "$config_path" "/etc/nginx/sites-enabled/"
}

# Function to update Nginx configuration with SSL
update_nginx_config_ssl() {
    local domain="\$1"
    local config_path="/etc/nginx/sites-available/$domain"

    cat > "$config_path" << EOF
server {
    server_name $domain www.$domain;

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

    listen 443 ssl;
    ssl_certificate /etc/letsencrypt/live/$domain/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/$domain/privkey.pem;
    include /etc/letsencrypt/options-ssl-nginx.conf;
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem;
}

server {
    if (\$host = $domain) {
        return 301 https://\$host\$request_uri;
    }
    if (\$host = www.$domain) {
        return 301 https://\$host\$request_uri;
    }

    listen 80;
    server_name $domain www.$domain;
    return 404;
}
EOF
}

# Ensure the script is run with root privileges
if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root. Please try again with 'sudo'."
    exit 1
fi

# Step 0: Install necessary packages
echo "Checking and installing necessary packages..."
apt-get update
install_package "nginx"
install_package "certbot"
install_package "python3-certbot-nginx"

# Ensure required SSL configuration files exist
mkdir -p /etc/letsencrypt
download_file "/etc/letsencrypt/options-ssl-nginx.conf" "https://raw.githubusercontent.com/certbot/certbot/master/certbot-nginx/certbot_nginx/_internal/tls_configs/options-ssl-nginx.conf"
download_file "/etc/letsencrypt/ssl-dhparams.pem" "https://raw.githubusercontent.com/certbot/certbot/master/certbot/certbot/ssl-dhparams.pem"

# Step 1: Ask for the domain name and service port
read -p "Enter your domain name (e.g., example.com or subdomain.example.com): " DOMAIN
read -p "Enter the port your service is running on (e.g., 5000): " SERVICE_PORT

# Create Nginx server block
echo "Creating Nginx configuration for $DOMAIN..."
create_nginx_config "$DOMAIN" "$SERVICE_PORT"

# Test Nginx configuration and reload
nginx -t && systemctl reload nginx
echo "Nginx configuration for $DOMAIN has been added and enabled."

# Step 2: Prompt user to update DNS
echo "Please ensure that the DNS settings for $DOMAIN and www.$DOMAIN are correctly configured to point to this server's IP address."
read -p "Press Enter to continue after you've confirmed the DNS settings..."

# Step 3: Run Certbot to obtain the certificate using nginx plugin
echo "Obtaining and installing SSL certificate for $DOMAIN and www.$DOMAIN..."
certbot --nginx -d "$DOMAIN" -d "www.$DOMAIN"

# Update Nginx configuration to enable SSL
echo "Updating Nginx configuration with SSL settings..."
update_nginx_config_ssl "$DOMAIN"

# Reload Nginx to apply the SSL certificate
nginx -t && systemctl reload nginx

echo "Setup complete. $DOMAIN and www.$DOMAIN are now configured with HTTPS."
