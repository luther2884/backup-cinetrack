import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class UserProfileScreen extends StatefulWidget {
  final String userId;
  final Map<String, dynamic> userData;

  const UserProfileScreen({super.key, required this.userId, required this.userData});

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  bool _isFollowing = false;
  final String _currentUserId = FirebaseAuth.instance.currentUser!.uid;

  @override
  void initState() {
    super.initState();
    _checkFollowingStatus();
  }

  Future<void> _checkFollowingStatus() async {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(_currentUserId)
        .collection('following')
        .doc(widget.userId)
        .get();
    
    if (mounted) {
      setState(() {
        _isFollowing = doc.exists;
      });
    }
  }

  Future<void> _toggleFollow() async {
    final followingRef = FirebaseFirestore.instance
        .collection('users')
        .doc(_currentUserId)
        .collection('following')
        .doc(widget.userId);

    final followersRef = FirebaseFirestore.instance
        .collection('users')
        .doc(widget.userId)
        .collection('followers')
        .doc(_currentUserId);

    if (_isFollowing) {
      await followingRef.delete();
      await followersRef.delete();
    } else {
      // Fetch current user's data for the notification
      final currentUserDoc = await FirebaseFirestore.instance.collection('users').doc(_currentUserId).get();
      final currentUsername = currentUserDoc.data()?['username'] ?? 'User';

      await followingRef.set({'timestamp': FieldValue.serverTimestamp()});
      await followersRef.set({'timestamp': FieldValue.serverTimestamp()});
      
      // Log activity with actual names
      await FirebaseFirestore.instance.collection('activity').add({
        'fromUserId': _currentUserId,
        'fromUsername': currentUsername,
        'toUserId': widget.userId,
        'toUsername': widget.userData['username'] ?? 'Friend',
        'type': 'follow',
        'message': 'started following', // Removed 'you' to make it flexible
        'timestamp': FieldValue.serverTimestamp(),
      });
    }

    if (mounted) {
      setState(() {
        _isFollowing = !_isFollowing;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const accentGreen = Color(0xFF00C030);
    final profileImg = widget.userData['profileImageUrl'] ?? '';

    return Scaffold(
      backgroundColor: const Color(0xFF14181C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.userData['username']?.toUpperCase() ?? 'PROFILE', 
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 2)),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(24.0),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 40,
                  backgroundColor: Colors.white10,
                  backgroundImage: profileImg != '' 
                    ? (profileImg.startsWith('http') 
                        ? NetworkImage(profileImg) 
                        : MemoryImage(base64Decode(profileImg))) as ImageProvider
                    : null,
                  child: profileImg == '' ? const Icon(Icons.person, size: 40, color: Colors.white24) : null,
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(widget.userData['fullName'] ?? 'User', 
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.white)),
                      const SizedBox(height: 8),
                      ElevatedButton(
                        onPressed: _toggleFollow,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _isFollowing ? Colors.white10 : accentGreen,
                          foregroundColor: _isFollowing ? Colors.white : Colors.black,
                          minimumSize: const Size(double.infinity, 36),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        child: Text(_isFollowing ? 'FOLLOWING' : 'FOLLOW', 
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Colors.white10),
          Expanded(
            child: DefaultTabController(
              length: 2,
              child: Column(
                children: [
                  const TabBar(
                    indicatorColor: accentGreen,
                    tabs: [
                      Tab(text: 'LIKES'),
                      Tab(text: 'ACTIVITY'),
                    ],
                  ),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _buildLikesGrid(),
                        _buildActivityList(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLikesGrid() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .doc(widget.userId)
          .collection('likedMovies')
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) return const Center(child: Text('No liked movies yet.', style: TextStyle(color: Colors.grey)));

        return GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3, childAspectRatio: 0.67, crossAxisSpacing: 8, mainAxisSpacing: 8),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final movie = docs[index].data() as Map<String, dynamic>;
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                image: DecorationImage(image: NetworkImage(movie['img'] ?? ''), fit: BoxFit.cover),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildActivityList() {
    return StreamBuilder<QuerySnapshot>(
      // Removed orderBy to avoid composite index requirement, sorting in-memory instead
      stream: FirebaseFirestore.instance
          .collection('reviews')
          .where('userId', isEqualTo: widget.userId)
          .snapshots(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = List.from(snapshot.data!.docs);
        if (docs.isEmpty) return const Center(child: Text('No recent activity.', style: TextStyle(color: Colors.grey)));

        // Sort in memory
        docs.sort((a, b) {
          final t1 = (a.data() as Map<String, dynamic>)['timestamp'] as Timestamp?;
          final t2 = (b.data() as Map<String, dynamic>)['timestamp'] as Timestamp?;
          if (t1 == null) return 1;
          if (t2 == null) return -1;
          return t2.compareTo(t1);
        });

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final review = docs[index].data() as Map<String, dynamic>;
            return Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Image.network(review['movieImg'] ?? '', width: 40, height: 60, fit: BoxFit.cover),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Reviewed ${review['movieTitle']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        Text(review['reviewText'] ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
