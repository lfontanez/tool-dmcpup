#!/bin/bash
set -euo pipefail  # Exit on error, undefined vars, pipe failures

# Colors and Emoji
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly BLUE='\033[0;34m'
readonly YELLOW='\033[1;33m'
readonly NC='\033[0m'
readonly INFO="👉"
readonly SUCCESS="✅"
readonly ERROR="❌"
readonly WARNING="⚠️"

# Configuration
readonly SCRIPT_NAME="$(basename "$0")"
readonly PID_DIR="/tmp/dockermcp"
readonly PORTS=(7000 7001 7002 7003)
readonly GATEWAY_PORT=8811
readonly ARCHON_PORT=8051
readonly C4AI_PORT=11235
readonly ARCHON_MCPO_PORT=7000
readonly DOCKER_MCPO_PORT=7001
readonly C4AI_MCPO_PORT=7002
readonly GMAIL_MCPO_PORT=7003
readonly DOCKER_CONTEXT="desktop-linux"

# ASCII Docker Whale Logo
readonly BLUE_WHALE=$(cat << 'EOF'
        .
       ":"
     ___:____     |"\/"|
   ,'        `.    \  /
   |  O        \___/  |
 ~^~^~^~^~^~^~^~^~^~^~^~^~
EOF
)

# Logging functions
log_info() { echo -e "${INFO} $*${NC}"; }
log_success() { echo -e "${SUCCESS} ${GREEN}$*${NC}"; }
log_error() { echo -e "${ERROR} ${RED}$*${NC}" >&2; }
log_warning() { echo -e "${WARNING} ${YELLOW}$*${NC}"; }

# Function to ensure Docker context is set correctly
ensure_docker_context() {
    log_info "Setting Docker context to '$DOCKER_CONTEXT'..."
    
    # Check if the context exists
    if ! docker context ls --format '{{.Name}}' | grep -q "^${DOCKER_CONTEXT}$"; then
        log_error "Docker context '$DOCKER_CONTEXT' does not exist!"
        log_error "Available contexts:"
        docker context ls
        exit 1
    fi
    
    # Set the Docker context
    if ! docker context use "$DOCKER_CONTEXT" &>/dev/null; then
        log_error "Failed to set Docker context to '$DOCKER_CONTEXT'"
        exit 1
    fi
    
    # Verify the context was set
    local current_context
    current_context=$(docker context show 2>/dev/null)
    if [[ "$current_context" != "$DOCKER_CONTEXT" ]]; then
        log_error "Docker context verification failed. Expected '$DOCKER_CONTEXT', got '$current_context'"
        exit 1
    fi
    
    log_success "Docker context set to '$DOCKER_CONTEXT'"
}

# Function to display ASCII logo with custom colors
show_ascii() {
    echo -e "\n${BLUE}${BLUE_WHALE}${NC}\n"
    echo -e "${YELLOW}Docker MCP Up${NC} ${BLUE}(dmcpu)${NC}"
    echo -e "Version: 1.0.1"
    echo ""
    echo -e "Created by: Leamsi Fontánez (leamsi.fontanez@gmail.com)"
    echo ""
    echo -e "${GREEN}R1 Software${NC}"
    echo -e "${NC}The soul is in the software${NC}"
    echo ""

}

check_dependencies() {
    local deps=("docker" "lsof" "uvx" "npx")
    local missing=()
    
    for dep in "${deps[@]}"; do
        if ! command -v "$dep" &> /dev/null; then
            missing+=("$dep")
        fi
    done
    
    if [[ ${#missing[@]} -gt 0 ]]; then
        log_error "Missing dependencies: ${missing[*]}"
        log_error "Please install the missing dependencies and try again."
        exit 1
    fi
}

create_pid_dir() {
    if [[ ! -d "$PID_DIR" ]]; then
        mkdir -p "$PID_DIR" || {
            log_error "Failed to create PID directory: $PID_DIR"
            exit 1
        }
    fi
}

kill_all() {
    kill_by_port
    stop_archon
    stop_crawl4ai
    return 0
}

# Improved port killing with better error handling
kill_by_port() {
    log_info "Stopping services on ports: ${PORTS[*]}..."
    
    local killed_any=false
    
    for port in "${PORTS[@]}"; do
        # Validate port number
        if ! [[ "$port" =~ ^[0-9]+$ ]] || [[ "$port" -lt 1 || "$port" -gt 65535 ]]; then
            log_warning "Invalid port number: $port"
            continue
        fi
        
        # Get PIDs more safely
        local pids
        pids=$(lsof -ti :"$port" 2>/dev/null || true)
        
        if [[ -n "$pids" ]]; then
            log_info "Stopping processes on port $port (PIDs: $pids)..."
            for pid in $pids; do
                if kill -0 "$pid" 2>/dev/null; then
                    if kill -TERM "$pid" 2>/dev/null; then
                        # Give process time to terminate gracefully
                        sleep 2
                        # Force kill if still running
                        if kill -0 "$pid" 2>/dev/null; then
                            kill -KILL "$pid" 2>/dev/null || true
                        fi
                        killed_any=true
                    fi
                fi
            done
        fi
    done
    
    # Clean up PID files
    rm -f "$PID_DIR"/*.pid 2>/dev/null || true
    
    if [[ "$killed_any" == true ]]; then
        log_success "Services stopped successfully!"
    else
        log_info "No services were running on specified ports."
    fi
}

# Improved service starting with better error handling
start_service() {
    local service_name="$1"
    local port="$2"
    local command="$3"
    local pid_file="$PID_DIR/${service_name// /_}.pid"  # Replace spaces with underscores
    
    log_info "Starting $service_name on port $port..."
    
    # Check if port is already in use
    if lsof -ti :"$port" &>/dev/null; then
        log_error "Port $port is already in use!"
        return 1
    fi
    
    # Start service in background with nohup and capture PID
    nohup bash -c "$command" > /dev/null 2>&1 &
    local pid=$!
    
    # Save PID
    echo "$pid" > "$pid_file"
    
    # Wait a moment and check if process is still running
    sleep 2  # Increased wait time
    if ! kill -0 "$pid" 2>/dev/null; then
        log_error "Failed to start $service_name"
        rm -f "$pid_file"
        return 1
    fi
    
    # Additional check: verify the port is actually listening
    local retries=0
    while [[ $retries -lt 10 ]]; do
        if lsof -ti :"$port" &>/dev/null; then
            log_success "$service_name started successfully (PID: $pid)"
            return 0
        fi
        sleep 1
        ((retries++))
    done
    
    log_error "Failed to start $service_name - port $port not listening"
    kill "$pid" 2>/dev/null || true
    rm -f "$pid_file"
    return 1
}

start_gateway() {

#    if start_service "Docker MCP Gateway" "$GATEWAY_PORT" \
#        "docker mcp gateway run --transport streaming --port $GATEWAY_PORT > /dev/null 2>&1"; then
#        echo -e "Gateway URL: ${BLUE}http://localhost:$GATEWAY_PORT${NC}"
        return 0
#    else
#        return 1
#    fi
}

start_mcpo_docker() {
    if start_service "MCPO Docker MCP" "$DOCKER_MCPO_PORT" \
        "uvx mcpo --port $DOCKER_MCPO_PORT -- docker mcp gateway run > /dev/null 2>&1"; then
        echo -e "OpenAi Compatible Tool Docs: ${GREEN}http://localhost:$DOCKER_MCPO_PORT/docs/${NC}"
	echo -e "MCPO URL: ${BLUE}http://localhost:$DOCKER_MCPO_PORT${NC}"
        return 0
    else
        return 1
    fi
}

start_archon() {
   log_info "Starting Archon container..."
   docker --context "$DOCKER_CONTEXT" compose -f /home/lfontanez/dev/archon/docker-compose.yml start
   echo -e "Archon UI: ${BLUE}http://localhost:3737${NC}"
   echo -e "Archon MCP: ${BLUE}http://localhost:$ARCHON_PORT${NC}"
   return 0
}

stop_archon() {
    log_info "Stopping Archon container..."
    docker --context "$DOCKER_CONTEXT" compose -f /home/lfontanez/dev/archon/docker-compose.yml stop
    echo -e "Archon stopped!"
}

start_mcpo_archon() {
    if start_service "MCPO Archon" "$ARCHON_MCPO_PORT" \
        "mcpo --port $ARCHON_MCPO_PORT -- npx mcp-remote http://localhost:$ARCHON_PORT/mcp --allow-http > /dev/null 2>&1"; then
        echo -e "OpenAI Compatible Tool Docs: ${GREEN}http://localhost:$ARCHON_MCPO_PORT/docs/${NC}"
        echo -e "MCPO URL: ${BLUE}http://localhost:$ARCHON_MCPO_PORT${NC}"
        return 0
    else
        return 1
    fi
}

start_crawl4ai() {
    log_info "Starting Crawl4Ai container..."
    docker --context "$DOCKER_CONTEXT" container start crawl4ai
    echo -e "Crawl4Ai Playground: ${BLUE}http://localhost:$C4AI_PORT/playground/${NC}"
    echo -e "Crawl4Ai MCP: ${BLUE}http://localhost:$C4AI_PORT${NC}"
    return 0
}

stop_crawl4ai() {
    log_info "Stopping Crawl4Ai container..."
    docker --context "$DOCKER_CONTEXT" container stop crawl4ai
    echo -e "Crawl4Ai stopped!"
}

start_mcpo_crawl4ai() {
    if start_service "MCPO Crawl4Ai" "$C4AI_MCPO_PORT" \
        "mcpo --port $C4AI_MCPO_PORT -- npx mcp-remote http://localhost:$C4AI_PORT/mcp/sse --allow-http > /dev/null 2>&1"; then
        echo -e "OpenAI Compatible Tool Docs: ${GREEN}http://localhost:$C4AI_MCPO_PORT/docs/${NC}"
        echo -e "MCPO URL: ${BLUE}http://localhost:$C4AI_MCPO_PORT${NC}"
        return 0
    else
        return 1
    fi
}

start_mcpo_gmail() {
    if start_service "MCPO gMail" "$GMAIL_MCPO_PORT" \
        "uvx mcpo --port $GMAIL_MCPO_PORT -- npx @gongrzhe/server-gmail-autoauth-mcp > /dev/null 2>&1"; then
        echo -e "OpenAI Compatible Tool Docs: ${GREEN}http://localhost:$GMAIL_MCPO_PORT/docs/${NC}"
        echo -e "MCPO URL: ${BLUE}http://localhost:$GMAIL_MCPO_PORT${NC}"
        return 0
    else
        return 1
    fi
}

start_all() {
    show_ascii
    ensure_docker_context
    check_dependencies
    create_pid_dir
    
    # Kill existing services
    kill_all
    
    local gateway_started=false
    local docker_mcpo_started=false
    local archon_started=false
    local archon_mcpo_started=false
    local c4ai_started=false
    local c4ai_mcpo_started=false
    local gmail_mcpo_started=false
    
    # Start gateway first
    if start_gateway; then
        gateway_started=true
        sleep 20  # Wait for gateway to be ready
        
        if start_mcpo_docker; then
            docker_mcpo_started=true
        fi
    fi
    # Start Archon container first
    if start_archon; then
        archon_started=true
        sleep 20  # Wait for container to be ready
        
        # Start MCPO services
        if start_mcpo_archon; then
            archon_mcpo_started=true
        fi   
    fi 
    # Start Crawl4ai container first
    if start_crawl4ai; then
        c4ai_started=true
        sleep 10  # Wait for container to be ready
          
        # Start C4AI services
        if start_mcpo_crawl4ai; then
            c4ai_mcpo_started=true
        fi      
    fi 
    # Start gMail services
    if start_mcpo_gmail; then
        gmail_mcpo_started=true
    fi    
    # Report results
    echo ""
    if [[ "$gateway_started" == true && "$archon_started" == true && "$c4ai_started" == true && "$archon_mcpo_started" == true && "$c4ai_mcpo_started" == true && "$docker_mcpo_started" == true && "$gmail_mcpo_started" == true ]]; then
        log_success "All services started successfully!"
    elif [[ "$gateway_started" == true && "$archon_started" == true ]]; then
        log_warning "Some MCPO services failed to start!"
        if [[ "$docker_mcpo_started" == false ]]; then
            log_error "MCPO Docker MCP failed to start"
        fi
        if [[ "$archon_mcpo_started" == false ]]; then
            log_error "MCPO Archon failed to start"
        fi
        if [[ "$c4ai_mcpo_started" == false ]]; then
            log_error "MCPO Crawl4Ai failed to start"
        fi  
        if [[ "$gmail_mcpo_started" == false ]]; then
            log_error "MCPO gMail failed to start"
        fi  
    else
        log_error "Failed to start - stopping all services"
        kill_all
        exit 1
    fi
    
    show_status
}

# Enhanced status display
show_status() {
    show_ascii
    
    # Display current Docker context
    local current_context
    current_context=$(docker context show 2>/dev/null || echo "unknown")
    echo -e "\n${BLUE}Docker Context:${NC}"
    if [[ "$current_context" == "$DOCKER_CONTEXT" ]]; then
        echo -e "  Current context: ${GREEN}$current_context${NC}"
    else
        echo -e "  Current context: ${YELLOW}$current_context${NC} ${RED}(Expected: $DOCKER_CONTEXT)${NC}"
    fi
    
    echo -e "\n${BLUE}Service Status:${NC}"
    
    # Check MCPO ports
    for port in "${PORTS[@]}"; do
        if lsof -ti :"$port" &>/dev/null; then
            echo -e "  Port $port: ${GREEN}Running${NC}"
        else
            echo -e "  Port $port: ${RED}Stopped${NC}"
        fi
    done
    
    # Check Docker container status
    echo -e "\n${BLUE}Container Status:${NC}"
    
    # Check Archon container
    if docker --context "$DOCKER_CONTEXT" compose -f /home/lfontanez/dev/archon/docker-compose.yml ps | grep -q "Up"; then
        echo -e "  Archon Container: ${GREEN}Running${NC}"
    else
        echo -e "  Archon Container: ${RED}Stopped${NC}"
    fi
    
    # Check Crawl4ai container
    if docker --context "$DOCKER_CONTEXT" container inspect -f '{{.State.Running}}' crawl4ai 2>/dev/null | grep -q "true"; then
        echo -e "  Crawl4ai Container: ${GREEN}Running${NC}"
    else
        echo -e "  Crawl4ai Container: ${RED}Stopped${NC}"
    fi
    
    echo -e "\n${BLUE}Service URLs:${NC}"
    if lsof -ti :"$ARCHON_PORT" &>/dev/null; then
        echo -e "  Archon MCP: ${GREEN}http://localhost:$ARCHON_PORT/mcp${NC}"
        echo -e "  UI: ${GREEN}http://localhost:3737${NC}"
    fi
    echo "- - -"
    if lsof -ti :"$ARCHON_MCPO_PORT" &>/dev/null; then
        echo -e "  MCPO Archon: ${GREEN}http://localhost:$ARCHON_MCPO_PORT${NC}"
        echo -e "  OpenApi JSON: ${BLUE}http://localhost:$ARCHON_MCPO_PORT/openapi.json${NC}"
        echo -e "  Auto-docs: ${GREEN}http://localhost:$ARCHON_MCPO_PORT/docs${NC}"
    fi
#    echo "- - -"
#    if lsof -ti :"$GATEWAY_PORT" &>/dev/null; then
#        echo -e "  Docker MCP Gateway: ${GREEN}http://localhost:$GATEWAY_PORT/mcp${NC}"
#        echo -e "  ${GREEN}Configure your MCP servers in Docker Desktop${NC}"
#    fi
    echo "- - -"
    if lsof -ti :"$DOCKER_MCPO_PORT" &>/dev/null; then
        echo -e "  MCPO Docker: ${GREEN}http://localhost:$DOCKER_MCPO_PORT${NC}"
        echo -e "  OpenApi JSON: ${BLUE}http://localhost:$DOCKER_MCPO_PORT/openapi.json${NC}"
        echo -e "  Auto-docs: ${GREEN}http://localhost:$DOCKER_MCPO_PORT/docs${NC}"
    fi
    echo "- - -"
    if lsof -ti :"$C4AI_PORT" &>/dev/null; then
        echo -e "  Crawl4Ai MCP: ${GREEN}http://localhost:$C4AI_PORT/mcp/sse${NC}"
        echo -e "  Playground: ${GREEN}http://localhost:$C4AI_PORT/playground/${NC}"
    fi
    echo "- - -" 
    if lsof -ti :"$C4AI_MCPO_PORT" &>/dev/null; then
        echo -e "  MCPO Crawl4ai: ${GREEN}http://localhost:$C4AI_MCPO_PORT${NC}"
        echo -e "  OpenApi JSON: ${BLUE}http://localhost:$C4AI_MCPO_PORT/openapi.json${NC}"
        echo -e "  Auto-docs: ${GREEN}http://localhost:$C4AI_MCPO_PORT/docs${NC}"
    fi
    echo "- - -"
    if lsof -ti :"$GMAIL_MCPO_PORT" &>/dev/null; then
        echo -e "  MCPO gMail: ${GREEN}http://localhost:$GMAIL_MCPO_PORT${NC}"
        echo -e "  OpenApi JSON: ${BLUE}http://localhost:$GMAIL_MCPO_PORT/openapi.json${NC}"
        echo -e "  Auto-docs: ${GREEN}http://localhost:$GMAIL_MCPO_PORT/docs${NC}"
    fi
}

show_help() {
    show_ascii
    echo -e "${BLUE}Usage:${NC} $SCRIPT_NAME [OPTIONS]"
    echo ""
    echo -e "${BLUE}Options:${NC}"
    echo -e "  ${YELLOW}-h${NC}, ${YELLOW}--help${NC}           Show this help message and exit"
    echo -e "  ${YELLOW}-s${NC}, ${YELLOW}--start${NC}          Start all MCP services"
    echo -e "  ${YELLOW}-k${NC}, ${YELLOW}--kill${NC}           Kill all existing MCP services"
    echo -e "  ${YELLOW}-a${NC}, ${YELLOW}--ascii${NC}          Display ASCII logo"
    echo -e "  ${YELLOW}--status${NC}              Show service status"
    echo ""
    echo -e "${BLUE}Examples:${NC}"
    echo "  $SCRIPT_NAME --start"
    echo "  $SCRIPT_NAME --kill"
    echo "  $SCRIPT_NAME --status"
    echo "  $SCRIPT_NAME --ascii"
}

main() {
    if [[ $# -eq 0 ]]; then
        show_help
        exit 0
    fi
    
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -h|--help)
                show_help
		echo ""
                exit 0
                ;;
            -s|--start)
                start_all
                echo ""
                exit 0
                ;;
            -k|--kill)
                kill_all
                echo ""
                exit 0
                ;;
            -a|--ascii)
                show_ascii
                echo ""
                exit 0
                ;;
            --status)
                show_status
                echo ""
                exit 0
                ;;
            *)
                log_error "Unknown option: '$1'"
                echo ""
                show_help
                echo ""
                exit 1
                ;;
        esac
    done
    echo ".\n"
    echo ".\n"
}

# Trap to clean up on script exit
trap 'echo -e "\n${YELLOW}Script interrupted${NC}"' INT TERM

# Execute main function
main "$@"
