const path = require('node:path');

module.exports = {
  apps: [
    {
      name: 'monitor-website',
      cwd: __dirname,
      script: path.join(__dirname, 'node_modules/next/dist/bin/next'),
      args: 'start -H 0.0.0.0 -p 3000',
      interpreter: 'node',
      env: { NODE_ENV: 'production' },
      max_memory_restart: '512M',
      autorestart: true,
    },
  ],
};
