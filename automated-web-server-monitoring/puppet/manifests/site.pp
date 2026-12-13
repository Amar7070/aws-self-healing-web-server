# Puppet manifest: site.pp
# Responsibility: Enforce Nginx package, baseline server configuration, and running service state.
# Ownership boundary:
#   - Puppet owns: nginx package, /etc/nginx/sites-available/default, /var/www/html dir permissions, nginx service.
#   - Ansible owns: static website files (/var/www/html/index.html, style.css, app.js) & NRPE/Nagios setup.

node default {
  # 1. Ensure Nginx package is installed
  package { 'nginx':
    ensure => installed,
  }

  # 2. Ensure document root directory exists with proper permissions
  file { '/var/www/html':
    ensure  => directory,
    owner   => 'www-data',
    group   => 'www-data',
    mode    => '0755',
    require => Package['nginx'],
  }

  # 3. Enforce Nginx default site configuration (demonstrates drift detection & restoration)
  file { '/etc/nginx/sites-available/default':
    ensure  => file,
    owner   => 'root',
    group   => 'root',
    mode    => '0644',
    content => "# Managed by Puppet - Do not edit manually (changes will be reverted)\nserver {\n    listen 80 default_server;\n    listen [::]:80 default_server;\n\n    root /var/www/html;\n    index index.html;\n\n    server_name _;\n\n    location / {\n        add_header Cache-Control \"no-cache\";\n        try_files \$uri \$uri/ =404;\n    }\n\n    location = /status.json {\n        add_header Cache-Control \"no-store, no-cache, must-revalidate\";\n        try_files \$uri =404;\n    }\n}\n",
    require => Package['nginx'],
    notify  => Exec['validate_nginx_config'],
  }

  # 4. Ensure sites-enabled symlink exists
  file { '/etc/nginx/sites-enabled/default':
    ensure  => link,
    target  => '/etc/nginx/sites-available/default',
    require => File['/etc/nginx/sites-available/default'],
    notify  => Exec['validate_nginx_config'],
  }

  # 5. Validate Nginx syntax before reloading service
  exec { 'validate_nginx_config':
    command     => '/usr/sbin/nginx -t',
    refreshonly => true,
    notify      => Service['nginx'],
  }

  # 6. Ensure Nginx service is running and enabled on boot
  service { 'nginx':
    ensure     => running,
    enable     => true,
    hasstatus  => true,
    hasrestart => true,
    require    => [Package['nginx'], File['/etc/nginx/sites-enabled/default']],
  }
}
