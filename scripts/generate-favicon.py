#!/usr/bin/env python3
"""
Generate a favicon.ico from the beer emoji 🍺

This script creates a simple favicon using the beer emoji.
Requires: pip install pillow
"""

try:
    from PIL import Image, ImageDraw, ImageFont
    import os
    
    # Create a 32x32 image with transparent background
    size = 32
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    
    # Try to use a system font that supports emoji
    try:
        # Try different font paths for different systems
        font_paths = [
            '/System/Library/Fonts/Apple Color Emoji.ttc',  # macOS
            '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf',  # Linux
            'C:\\Windows\\Fonts\\seguiemj.ttf',  # Windows
        ]
        
        font = None
        for font_path in font_paths:
            if os.path.exists(font_path):
                font = ImageFont.truetype(font_path, 28)
                break
        
        if font is None:
            print("⚠️  No emoji font found. Using default font.")
            font = ImageFont.load_default()
    except Exception as e:
        print(f"⚠️  Could not load emoji font: {e}")
        font = ImageFont.load_default()
    
    # Draw the beer emoji
    emoji = "🍺"
    
    # Get text bounding box to center it
    bbox = draw.textbbox((0, 0), emoji, font=font)
    text_width = bbox[2] - bbox[0]
    text_height = bbox[3] - bbox[1]
    
    # Center the emoji
    x = (size - text_width) // 2 - bbox[0]
    y = (size - text_height) // 2 - bbox[1]
    
    draw.text((x, y), emoji, font=font, embedded_color=True)
    
    # Save as ICO (multiple sizes for better compatibility)
    output_path = 'hohohold-my-beer/frontend/favicon.ico'
    
    # Create multiple sizes for the ICO file
    sizes = [(16, 16), (32, 32), (48, 48)]
    images = []
    
    for ico_size in sizes:
        resized = img.resize(ico_size, Image.Resampling.LANCZOS)
        images.append(resized)
    
    # Save as ICO with multiple sizes
    images[0].save(
        output_path,
        format='ICO',
        sizes=[(img.width, img.height) for img in images],
        append_images=images[1:]
    )
    
    print(f"✅ Favicon created successfully: {output_path}")
    print(f"   Sizes included: {', '.join([f'{s[0]}x{s[1]}' for s in sizes])}")
    
except ImportError:
    print("❌ Error: Pillow library not installed")
    print("   Install with: pip install pillow")
    print("")
    print("Alternative: Download a beer emoji favicon from:")
    print("   https://favicon.io/emoji-favicons/beer-mug/")
    exit(1)
except Exception as e:
    print(f"❌ Error creating favicon: {e}")
    print("")
    print("Alternative: Download a beer emoji favicon from:")
    print("   https://favicon.io/emoji-favicons/beer-mug/")
    exit(1)
