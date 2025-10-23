# dmcpu - Docker MCP Up

A comprehensive service manager for MCP (Model Context Protocol) services and their MCPO (MCP Orchestrator) proxies. This tool simplifies the management of multiple MCP-based AI assistant services with a single command.

## 🐋 What is dmcpu?

dmcpu (Docker MCP Up) is a bash script that orchestrates and manages multiple MCP services, providing:

- **Service Lifecycle Management**: Start, stop, and monitor MCP services
- **Port Management**: Automatic port conflict resolution
- **Dependency Checking**: Validates required tools and dependencies
- **Status Monitoring**: Real-time service status display
- **Graceful Shutdown**: Clean termination of all services

## 🏗️ Architecture

### Services Managed

| Service | Port | Description |
|---------|------|-------------|
| Docker MCP Gateway | 8811 | Main MCP gateway service |
| MCPO Docker MCP | 7001 | Orchestrator for Docker MCP |
| Archon MCP | 8051 | Knowledge management system |
| MCPO Archon | 7000 | Orchestrator for Archon |
| Crawl4AI | 11235 | Web crawling service |
| MCPO Crawl4AI | 7002 | Orchestrator for Crawl4AI |

### Service Dependencies

- **Docker MCP Gateway**: Uses `docker mcp gateway`
- **MCPO Services**: Uses `uvx mcpo` and `npx mcp-remote`
- **Archon**: Docker container from `/home/lfontanez/dev/archon/`
- **Crawl4AI**: Docker container named `crawl4ai`

## 📋 Prerequisites

### Required Tools
- `docker` - Container runtime
- `lsof` - Port monitoring
- `uvx` - Python tool installer
- `npx` - Node.js package runner

### Docker Containers
- **Archon**: Available at `/home/lfontanez/dev/archon/`
- **Crawl4AI**: Container named `crawl4ai` must exist

## 🚀 Usage

### Start All Services
```bash
./dmcpu.sh --start
```

### Stop All Services
```bash
./dmcpu.sh --kill
```

### Check Service Status
```bash
./dmcpu.sh --status
```

### Display ASCII Logo
```bash
./dmcpu.sh --ascii
```

### Show Help
```bash
./dmcpu.sh --help
```

## 🔧 Service Startup Order

1. **Docker MCP Gateway** (Port 8811)
2. **MCPO Docker MCP** (Port 7001)
3. **Archon Container** (Port 8051)
4. **MCPO Archon** (Port 7000)
5. **Crawl4AI Container** (Port 11235)
6. **MCPO Crawl4AI** (Port 7002)

## 🎯 Features

### Service Management
- **Automatic PID Management**: Tracks service processes
- **Port Conflict Detection**: Prevents port collisions
- **Graceful Termination**: Proper service shutdown
- **Health Checks**: Validates service startup

### User Experience
- **Colorful Output**: Easy-to-read terminal output
- **ASCII Art**: Fun Docker whale logo
- **Progress Indicators**: Clear startup progress
- **Error Handling**: Comprehensive error messages

### Safety Features
- **Dependency Validation**: Checks for required tools
- **Process Validation**: Confirms service health
- **Cleanup**: Removes PID files on exit
- **Signal Handling**: Proper interrupt handling

## 🛠️ Technical Details

### Configuration
- **PID Directory**: `/tmp/dockermcp/`
- **Port Range**: 7000-7002, 8811, 8051, 11235
- **Timeout**: 10 retries for port validation

### Error Handling
- Validates port numbers (1-65535)
- Checks process health after startup
- Provides detailed error messages
- Automatic cleanup on failures

## 🐛 Troubleshooting

### Common Issues

**Port Already in Use**
```bash
# Check what's using the port
lsof -i :8811
# Kill conflicting process
kill -9 <PID>
```

**Missing Dependencies**
```bash
# Install missing tools
npm install -g @modelcontextprotocol/inspector
pip install uv
```

**Container Not Found**
- Ensure Archon directory exists at `/home/lfontanez/dev/archon/`
- Verify Crawl4AI container exists: `docker ps -a | grep crawl4ai`

### Debug Mode
For detailed debugging, you can modify the script to remove output redirection:
```bash
# Remove "> /dev/null 2>&1" from service commands
# to see detailed output
```

## 📝 Development

### File Structure
```
dmcpu/
├── dmcpu.sh          # Main service manager script
├── README.md         # This documentation
└── .gitignore        # Git ignore rules
```

### Adding New Services
To add a new service:
1. Add port to `PORTS` array
2. Create start function following existing patterns
3. Add to `start_all()` function with proper startup order
4. Update `show_status()` function

## 🤝 Contributing

1. Fork the repository
2. Create a feature branch
3. Make your changes
4. Test thoroughly
5. Submit a pull request

## 📄 License

Created by Leamsi Fontánez (leamsi.fontanez@gmail.com)

**R1 Software** - *The soul is in the software*