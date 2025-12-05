#!/bin/bash

echo "=== Docker Build Monitor ==="
echo ""

while true; do
    clear
    echo "=== Build Status at $(date '+%H:%M:%S') ==="
    echo ""

    # Check if build script is running
    if pgrep -f "build-and-push.sh" > /dev/null; then
        echo "✓ Build script is RUNNING"
    else
        echo "✗ Build script has finished or stopped"
    fi

    # Check if docker build is running
    if pgrep -f "docker.*build" > /dev/null; then
        echo "✓ Docker build is ACTIVE"
    else
        echo "✗ Docker build not detected"
    fi

    echo ""
    echo "--- Build Stages ---"

    # Check if image exists
    if docker image ls kogito-foureyes:latest | grep -q kogito-foureyes; then
        IMAGE_SIZE=$(docker image ls kogito-foureyes:latest --format "{{.Size}}")
        echo "✓ Stage 1: Maven Build - COMPLETE"
        echo "✓ Stage 2: Image Created - COMPLETE (Size: ${IMAGE_SIZE})"

        # Check if pushed to ECR
        ECR_URL="424438299555.dkr.ecr.us-east-1.amazonaws.com/kogito-foureyes"
        if aws ecr describe-images --repository-name kogito-foureyes --region us-east-1 --query 'imageDetails[0].imageTags[0]' --output text 2>/dev/null | grep -q latest; then
            echo "✓ Stage 3: Push to ECR - COMPLETE"
            echo ""
            echo "🎉 BUILD COMPLETE! 🎉"
            break
        else
            echo "⏳ Stage 3: Pushing to ECR - IN PROGRESS"
        fi
    else
        echo "⏳ Stage 1: Maven Build - IN PROGRESS"
        echo "   (This takes 3-5 minutes for dependency download and compilation)"
        echo "⏳ Stage 2: Image Creation - WAITING"
        echo "⏳ Stage 3: Push to ECR - WAITING"
    fi

    echo ""
    echo "--- Recent Docker Activity ---"
    docker ps -a --format "table {{.Status}}\t{{.Image}}" --filter "ancestor=maven:3.9-eclipse-temurin-17" 2>/dev/null | head -3

    echo ""
    echo "Press Ctrl+C to stop monitoring"
    sleep 5
done
