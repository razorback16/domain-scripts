#!/bin/bash

# Function to check if a package is installed
is_package_installed() {
    dpkg -l "$1" &> /dev/null
    return $?
}

# Function to install necessary packages
install_packages() {
    echo "Checking and installing necessary packages..."
    apt-get update
    if ! is_package_installed nginx; then
        apt-get install nginx -y
    fi
    if ! is_package_installed certbot || ! is_package_installed python3-certbot-nginx; then
        apt-get install certbot python3-certbot-nginx -y
    fi
}

# Function to ensure required files exist
ensure_required_files() {
    local files=(
        "/etc/letsencrypt/options-ssl-nginx.conf:https://raw.githubusercontent.com/certbot/certbot/master/certbot-nginx/certbot_nginx/_internal/tls_configs/options-ssl-nginx.conf"
        "/etc/letsencrypt/ssl-dhparams.pem:https://raw.githubusercontent.com/certbot/certbot/master/certbot/certbot/ssl-dhparams.pem"
    )

    for file_info in "${files[@]}"; do
        IFS=':' read -r file_path url <<< "$file_info"
        if [ ! -f "$file_path" ]; then
            echo "Downloading $(basename "$file_path")..."
            mkdir -p "$(dirname "$file_path")"
            wget "$url" -O "$file_path"
        fi
    done
}

# Updated function to create Nginx server block for multiple domains
create_nginx_config() {
    local primary_domain="$1"
    local service_port="$2"
    shift 2
    local additional_domains=("$@")
    local config_path="/etc/nginx/sites-available/$primary_domain"
    local enabled_path="/etc/nginx/sites-enabled/$primary_domain"

    if [ -f "$config_path" ] || [ -L "$enabled_path" ]; then
        echo "Error: Configuration for $primary_domain already exists. Please remove the existing configuration or choose a different domain."
        exit 1
    fi

    local server_names="$primary_domain ${additional_domains[*]}"

    cat > "$config_path" << EOF
server {
    server_name $server_names;

    $LOCATION_BLOCK

    listen 80;
}
EOF

    ln -s "$config_path" /etc/nginx/sites-enabled/
    nginx -t && systemctl reload nginx
    echo "Nginx configuration for $server_names has been added and enabled."
}

# Updated function to obtain SSL certificate for multiple domains
obtain_ssl_certificate() {
    local domains=("$@")
    local domain_args=""
    for domain in "${domains[@]}"; do
        domain_args="$domain_args -d $domain"
    done
    echo "Obtaining and installing SSL certificate for ${domains[*]}..."
    certbot --nginx $domain_args
}

# Updated function to update Nginx configuration with SSL for multiple domains
update_nginx_config_with_ssl() {
    local primary_domain="$1"
    shift
    local additional_domains=("$@")
    local config_path="/etc/nginx/sites-available/$primary_domain"
    local server_names="$primary_domain ${additional_domains[*]}"

    cat > "$config_path" << EOF
server {
    server_name $server_names;

    $LOCATION_BLOCK

    listen 443 ssl; # managed by Certbot
    ssl_certificate /etc/letsencrypt/live/$primary_domain/fullchain.pem; # managed by Certbot
    ssl_certificate_key /etc/letsencrypt/live/$primary_domain/privkey.pem; # managed by Certbot
    include /etc/letsencrypt/options-ssl-nginx.conf; # managed by Certbot
    ssl_dhparam /etc/letsencrypt/ssl-dhparams.pem; # managed by Certbot
}

server {
    if (\$host = $primary_domain) {
        return 301 https://\$host\$request_uri;
    } # managed by Certbot
EOF

    for domain in "${additional_domains[@]}"; do
        cat >> "$config_path" << EOF
    if (\$host = $domain) {
        return 301 https://\$host\$request_uri;
    } # managed by Certbot
EOF
    done

    cat >> "$config_path" << EOF

    listen 80;
    server_name $server_names;
    return 404; # managed by Certbot
}
EOF

    nginx -t && systemctl reload nginx
    echo "Setup complete. $server_names are now configured with HTTPS."
}

# Main script execution
if [ "$(id -u)" -ne 0 ]; then
    echo "This script must be run as root. Please try again with 'sudo'."
    exit 1
fi

install_packages
ensure_required_files

read -p "Enter your primary domain name (e.g., example.com): " PRIMARY_DOMAIN
read -p "Enter additional domains/subdomains (space-separated, e.g., www.example.com api.example.com): " ADDITIONAL_DOMAINS
read -p "Enter the port your service is running on (e.g., 5000): " SERVICE_PORT

# Define the location block as a variable
LOCATION_BLOCK="location / {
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
    }"

create_nginx_config "$PRIMARY_DOMAIN" "$SERVICE_PORT" $ADDITIONAL_DOMAINS

echo "Please ensure that the DNS settings for $PRIMARY_DOMAIN and $ADDITIONAL_DOMAINS are correctly configured to point to this server's IP address."
read -p "Press Enter to continue after you've confirmed the DNS settings..."

obtain_ssl_certificate "$PRIMARY_DOMAIN" $ADDITIONAL_DOMAINS
update_nginx_config_with_ssl "$PRIMARY_DOMAIN" $ADDITIONAL_DOMAINS